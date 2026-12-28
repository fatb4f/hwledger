"""Phase-A 3-way polyglot pipeline: CUE v0.19 Tier-2 -> NDJSON -> Pydantic v2 -> CUE Tier-1 re-vet -> Polars/Parquet."""

from __future__ import annotations

import hashlib
import json
import os
import pathlib
import subprocess
import tempfile
from typing import Any

import polars as pl
import pyarrow.parquet as pq

from hwledger.models import ResolvedHardwareEntity
from hwledger.polars_schema import RESOLVED_ENTITY_POLARS_SCHEMA, SCHEMA_URL
from hwledger.wire import canonical_wire_json

CUE_BIN = os.environ.get("CUE_BIN", "cue")


def evaluate_batch_via_cue(
    repo_root: pathlib.Path,
    records: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Evaluate a batch of {workbench, input, evaluated_at?} specs via CUE v0.19 Tier-2."""
    with tempfile.TemporaryDirectory(prefix="hwledger-eval-", dir=repo_root) as tmpdir:
        tmp = pathlib.Path(tmpdir)
        cue_lines = [
            "package batch",
            'import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"',
            "resolved_batch: [",
        ]
        for rec in records:
            cue_lines.append(f"\t(e.#ResolveAgainstWorkbench & {json.dumps(rec, sort_keys=True)}).resolved,")
        cue_lines.append("]")
        cue_file = tmp / "batch.cue"
        cue_file.write_text("\n".join(cue_lines) + "\n", encoding="utf-8")

        rel = "./" + cue_file.relative_to(repo_root).as_posix()
        proc = subprocess.run(
            [CUE_BIN, "export", rel, "-e", "resolved_batch"],
            cwd=repo_root,
            text=True,
            capture_output=True,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(f"CUE Tier-2 batch evaluation failed:\n{proc.stderr}")
        out = json.loads(proc.stdout)
        assert isinstance(out, list) and len(out) == len(records)
        return out


def write_ndjson(rows: list[dict[str, Any]], dest: pathlib.Path) -> str:
    """Write canonical NDJSON lines and return the SHA-256 hex digest of the file."""
    lines = [json.dumps(row, sort_keys=True, separators=(",", ":"), allow_nan=False) for row in rows]
    raw = ("\n".join(lines) + "\n").encode("utf-8")
    dest.write_bytes(raw)
    return hashlib.sha256(raw).hexdigest()


def parse_ndjson_with_pydantic(ndjson_path: pathlib.Path) -> list[ResolvedHardwareEntity]:
    """Parse NDJSON strictly through generated Pydantic v2 StrictWireModel."""
    models: list[ResolvedHardwareEntity] = []
    for line in ndjson_path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        models.append(ResolvedHardwareEntity.model_validate_json(line))
    return models


def revet_models_against_tier1(repo_root: pathlib.Path, models: list[ResolvedHardwareEntity]) -> list[str]:
    """Serialize Pydantic models via canonical_wire_json and re-vet every record against Tier-1 CUE."""
    canonical_lines = [canonical_wire_json(m) for m in models]
    with tempfile.TemporaryDirectory(prefix="hwledger-revet-", dir=repo_root) as tmpdir:
        tmp = pathlib.Path(tmpdir)
        for idx, line in enumerate(canonical_lines):
            jpath = tmp / f"record_{idx}.json"
            jpath.write_text(line + "\n", encoding="utf-8")
            proc = subprocess.run(
                [CUE_BIN, "vet", "-c", "./schema/tier1", "-d", "#ResolvedHardwareEntitySchema", str(jpath)],
                cwd=repo_root,
                text=True,
                capture_output=True,
                check=False,
            )
            if proc.returncode != 0:
                raise RuntimeError(f"Tier-1 CUE re-vet failed on record {idx}:\n{proc.stderr}")
    return canonical_lines


def to_polars_frame(models: list[ResolvedHardwareEntity]) -> pl.DataFrame:
    """Project validated ResolvedHardwareEntity models into explicit Weaver-derived pl.Schema."""
    flat_rows: list[dict[str, Any]] = []
    for m in models:
        flat_rows.append(
            {
                "schema_version": m.schema_version,
                "entity_id": m.entity_id,
                "source_kind": m.source_kind,
                "taxon": m.taxon,
                "archetype": m.archetype,
                "workbench_id": m.workbench_id,
                "voltage_class": m.electrical.voltage_class,
                "isolation": m.electrical.isolation,
                "nominal_v": float(m.electrical.nominal_v) if m.electrical.nominal_v is not None else None,
                "max_v": float(m.electrical.max_v) if m.electrical.max_v is not None else None,
                "mount": m.pkg.mount,
                "friction": m.pkg.friction,
                "potted": m.pkg.potted,
                "active_buses": list(m.active_buses),
                "extra_buses_json": m.extra_buses_json,
                "entailed_bench_caps": list(m.entailed_bench_caps),
                "missing_bench_caps": list(m.missing_bench_caps),
                "skip_reasons": list(m.skip_reasons),
                "instant_skip": m.instant_skip,
                "h_hv": {
                    "name": m.cbf_verdicts.h_hv.name,
                    "admitted": m.cbf_verdicts.h_hv.admitted,
                    "margin": float(m.cbf_verdicts.h_hv.margin),
                    "reason": m.cbf_verdicts.h_hv.reason,
                },
                "h_rework": {
                    "name": m.cbf_verdicts.h_rework.name,
                    "admitted": m.cbf_verdicts.h_rework.admitted,
                    "margin": float(m.cbf_verdicts.h_rework.margin),
                    "reason": m.cbf_verdicts.h_rework.reason,
                },
                "h_salvage": {
                    "name": m.cbf_verdicts.h_salvage.name,
                    "admitted": m.cbf_verdicts.h_salvage.admitted,
                    "margin": float(m.cbf_verdicts.h_salvage.margin),
                    "reason": m.cbf_verdicts.h_salvage.reason,
                },
                "cbf_all_admitted": m.cbf_all_admitted,
                "collected_at": m.provenance.collected_at,
                "authority_revision": m.provenance.authority_revision,
                "input_sha256": m.provenance.input_sha256,
            }
        )
    return pl.DataFrame(flat_rows, schema=RESOLVED_ENTITY_POLARS_SCHEMA, strict=True)


def write_parquet_snapshot(
    df: pl.DataFrame,
    dest: pathlib.Path,
    *,
    ndjson_sha256: str,
    authority_revision: str,
) -> None:
    """Write immutable Parquet snapshot with Weaver schema URL, SHA-256, and QUDT unit metadata."""
    table = df.to_arrow()
    existing_meta = dict(table.schema.metadata or {})
    existing_meta.update(
        {
            b"hwledger.semconv_schema_url": SCHEMA_URL.encode("utf-8"),
            b"hwledger.ndjson_sha256": ndjson_sha256.encode("utf-8"),
            b"hwledger.authority_revision": authority_revision.encode("utf-8"),
            b"hwledger.qudt_units": json.dumps({"nominal_v": "unit:V", "max_v": "unit:V"}).encode("utf-8"),
        }
    )
    table = table.replace_schema_metadata(existing_meta)
    pq.write_table(table, dest)
