#!/usr/bin/env python3
"""Deterministic Tier-1 CUE -> JSON Schema Draft 2020-12 -> Pydantic v2 generator (HW-G3).

Wraps `cue def ./schema/tier1 -e '#ResolvedHardwareEntitySchema' --out jsonschema`
and pinned `datamodel-code-generator` (from `[dependency-groups] codegen` / `uv.lock`).
Never relies on a native `--check` CLI flag in `datamodel-codegen`; `--check` diffs
captured deterministic stdout bytes directly against `py/hwledger/models.py`.
"""

from __future__ import annotations

import argparse
import difflib
import json
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUTPUT_PATH = ROOT / "py" / "hwledger" / "models.py"
CUE_BIN = os.environ.get("CUE_BIN", "cue")


def export_tier1_jsonschema() -> dict:
    proc = subprocess.run(
        [
            CUE_BIN,
            "def",
            "./schema/tier1",
            "-e",
            "#ResolvedHardwareEntitySchema",
            "--out",
            "jsonschema",
        ],
        cwd=ROOT,
        text=True,
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        raise SystemExit(f"cue def jsonschema failed:\n{proc.stderr}")

    schema = json.loads(proc.stdout)
    # Fail-closed structural invariants on the exported Draft 2020-12 schema
    assert schema.get("$schema") == "https://json-schema.org/draft/2020-12/schema", (
        f"Unexpected JSON Schema dialect: {schema.get('$schema')}"
    )
    assert schema.get("additionalProperties") is False, (
        "Root #ResolvedHardwareEntitySchema must emit additionalProperties: false"
    )
    required = set(schema.get("required", []))
    for field in (
        "schema_version",
        "entity_id",
        "source_kind",
        "taxon",
        "electrical",
        "pkg",
        "provenance",
        "workbench_id",
        "active_buses",
        "extra_buses_json",
        "entailed_bench_caps",
        "missing_bench_caps",
        "skip_reasons",
        "instant_skip",
        "cbf_verdicts",
        "cbf_all_admitted",
    ):
        assert field in required, f"Missing required field {field!r} in exported JSON Schema"

    props = schema["properties"]
    for list_field in ("active_buses", "entailed_bench_caps", "missing_bench_caps", "skip_reasons"):
        assert props[list_field].get("type") == "array", f"{list_field} collapsed out of array type"
        assert "const" not in props[list_field], f"{list_field} collapsed to const: []"

    bus_defs = schema.get("$defs", {}).get("BusTraits", {}).get("properties", {})
    extra_bus_prop = bus_defs.get("extra", {})
    assert extra_bus_prop.get("type") == "object", "BusTraits.extra must be an object map"
    # CUE v0.19 emits patternProperties for [#ExtraBusKey]: bool
    pattern_props = extra_bus_prop.get("patternProperties", {})
    assert any(v.get("type") == "boolean" for v in pattern_props.values()), (
        f"BusTraits.extra values must be strictly typed boolean, got: {extra_bus_prop}"
    )
    return schema


def generate_models_source() -> str:
    schema = export_tier1_jsonschema()
    with tempfile.TemporaryDirectory(prefix="hwledger-codegen-") as tmpdir:
        tmp = pathlib.Path(tmpdir)
        schema_file = tmp / "resolved_entity.schema.json"
        schema_file.write_text(
            json.dumps(schema, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
        cmd = [
            sys.executable,
            "-m",
            "datamodel_code_generator",
            "--input",
            schema_file.name,
            "--input-file-type",
            "jsonschema",
            "--output-model-type",
            "pydantic_v2.BaseModel",
            "--base-class",
            "hwledger.wire.StrictWireModel",
            "--enum-field-as-literal",
            "all",
            "--use-standard-collections",
            "--use-union-operator",
            "--use-annotated",
            "--collapse-root-models",
            "--field-constraints",
            "--strict-nullable",
            "--extra-fields",
            "forbid",
            "--disable-timestamp",
            "--target-python-version",
            "3.12",
            "--class-name",
            "ResolvedHardwareEntity",
        ]
        proc = subprocess.run(
            cmd,
            cwd=tmp,
            text=True,
            capture_output=True,
            check=False,
        )
        if proc.returncode != 0:
            raise SystemExit(f"datamodel-code-generator failed:\n{proc.stderr}")

        source = proc.stdout
        if not source.endswith("\n"):
            source += "\n"
        # Ensure zero unguarded `Any` annotations leaked into generated wire models
        assert ": Any" not in source and "[Any" not in source, (
            "Generated Pydantic models unexpectedly contain Any typing"
        )
        return source


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate or check py/hwledger/models.py from Tier-1 CUE.")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Verify py/hwledger/models.py matches regenerated output byte-for-byte.",
    )
    args = parser.parse_args()

    generated = generate_models_source()

    if args.check:
        if not OUTPUT_PATH.exists():
            raise SystemExit(f"ERROR: Generated models file missing: {OUTPUT_PATH}")
        actual = OUTPUT_PATH.read_text(encoding="utf-8")
        if actual != generated:
            diff = "".join(
                difflib.unified_diff(
                    actual.splitlines(keepends=True),
                    generated.splitlines(keepends=True),
                    fromfile=str(OUTPUT_PATH),
                    tofile="generated(stdout)",
                )
            )
            raise SystemExit(
                f"ERROR: py/hwledger/models.py is out of sync with schema/tier1/contracts.cue.\n"
                f"Run: uv run --frozen --group codegen python scripts/generate_models.py\n\n{diff}"
            )
        print("HW-G3 Pydantic v2 Tier-1 models parity check passed (byte-for-byte match).")
        return

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_PATH.write_text(generated, encoding="utf-8")
    print(f"Wrote {OUTPUT_PATH.relative_to(ROOT)} ({len(generated.splitlines())} lines).")


if __name__ == "__main__":
    main()
