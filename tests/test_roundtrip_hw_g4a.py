#!/usr/bin/env python3
"""HW-G4a Phase-A 3-way polyglot round-trip & adversarial Pydantic v2 wire tests.

Exercises:
  Fixture JSON -> CUE v0.19 Tier-2 -> NDJSON -> Pydantic v2 StrictWireModel
  -> canonical_wire_json -> CUE Tier-1 re-vet -> Polars pl.Enum -> Parquet -> Read-back
"""

from __future__ import annotations

import json
import pathlib
import tempfile
import unittest

import polars as pl
import pyarrow.parquet as pq
from pydantic import ValidationError

from hwledger.models import ResolvedHardwareEntity
from hwledger.pipeline import (
    evaluate_batch_via_cue,
    parse_ndjson_with_pydantic,
    revet_models_against_tier1,
    to_polars_frame,
    write_ndjson,
    write_parquet_snapshot,
)
from hwledger.polars_schema import (
    HWLEDGER_ELECTRICAL_VOLTAGE_CLASS_ENUM,
    HWLEDGER_ENTITY_SOURCE_KIND_ENUM,
    HWLEDGER_ENTITY_TAXON_ENUM,
    RESOLVED_ENTITY_POLARS_SCHEMA,
    SCHEMA_URL,
)

ROOT = pathlib.Path(__file__).resolve().parents[1]
AUTHORITY_SHA = "4833279d1665f0560784954b086bc5d8028517d8"

PROV = {
    "source_kind": "manual_bench",
    "collector_id": "bench-roundtrip",
    "collected_at": "2026-12-28T12:00:00Z",
    "authority_revision": AUTHORITY_SHA,
    "input_sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
    "confidence": 0.98,
    "coverage_gaps": [],
}

BENCH_24V = {
    "schema_version": "hwledger.workbench-profile/v2",
    "workbench_id": "home-24v",
    "label": "24V ELV bench",
    "caps": {"multimeter": True, "soldering_iron": True, "esd_mat": True, "swd_jtag_debugger": True},
    "max_safe_voltage_v": 24,
    "hv_certified": False,
}

BENCH_HV = {
    "schema_version": "hwledger.workbench-profile/v2",
    "workbench_id": "hv-lab-valid",
    "label": "Certified HV lab",
    "caps": {"multimeter": True, "soldering_iron": True, "hv_isolation_xfmr": True, "hv_diff_probe": True},
    "max_safe_voltage_v": 500,
    "hv_certified": True,
    "hv_cert_expires_at": "2027-06-01T00:00:00Z",
}


class TestPhaseARoundTrip(unittest.TestCase):
    def test_three_way_roundtrip_and_parquet_metadata(self) -> None:
        batch_inputs = [
            {
                "workbench": BENCH_24V,
                "input": {
                    "schema_version": "hwledger.entity/v2",
                    "entity_id": "inv:stm32g431-01",
                    "source_kind": "inventory",
                    "taxon": "silicon:mcu",
                    "archetype": "motor-control-mcu",
                    "electrical": {"voltage_class": "elv_logic", "nominal_v": 3.3, "max_v": 3.6, "isolation": "none"},
                    "pkg": {"mount": "smd_gullwing", "friction": "moderate", "potted": False, "pitch_mm": 0.5},
                    "buses": {
                        "known": {"swd": True, "i2c": True, "uart": False},
                        "extra": {"z_lin_bus": True, "a_onewire": False, "m_qspi_octal": True},
                    },
                    "provenance": PROV,
                },
            },
            {
                "workbench": BENCH_24V,
                "input": {
                    "schema_version": "hwledger.entity/v2",
                    "entity_id": "inv:lv-dc-01",
                    "source_kind": "inventory",
                    "taxon": "power:dc_dc_conv",
                    "electrical": {"voltage_class": "lv_dc", "isolation": "functional"},
                    "pkg": {"mount": "module_socket", "friction": "trivial", "potted": False},
                    "provenance": PROV,
                },
            },
            {
                "workbench": BENCH_HV,
                "evaluated_at": "2026-12-28T12:00:00.5Z",
                "input": {
                    "schema_version": "hwledger.entity/v2",
                    "entity_id": "salv:psu-hv-01",
                    "source_kind": "salvage_donor",
                    "taxon": "power:ac_dc_psu",
                    "electrical": {"voltage_class": "mains_ac", "nominal_v": 240, "isolation": "reinforced"},
                    "pkg": {"mount": "tht", "friction": "moderate", "potted": False},
                    "provenance": PROV,
                },
            },
        ]

        resolved_dicts = evaluate_batch_via_cue(ROOT, batch_inputs)
        self.assertEqual(len(resolved_dicts), 3)

        with tempfile.TemporaryDirectory(prefix="hwledger-rt-") as tmpdir:
            tmp = pathlib.Path(tmpdir)
            ndjson_path = tmp / "resolved.ndjson"
            parquet_path = tmp / "resolved.parquet"

            ndjson_sha = write_ndjson(resolved_dicts, ndjson_path)
            cue_lines = ndjson_path.read_text(encoding="utf-8").splitlines()

            # 1. Strict Pydantic v2 deserialization
            models = parse_ndjson_with_pydantic(ndjson_path)
            self.assertEqual(len(models), 3)
            self.assertTrue(models[0].cbf_all_admitted)
            self.assertFalse(models[1].cbf_all_admitted)
            self.assertEqual(models[1].cbf_verdicts.h_hv.margin, -96)
            self.assertEqual(models[1].cbf_verdicts.h_hv.reason, "exceeds_workbench_max_safe_voltage")
            self.assertTrue(models[2].cbf_all_admitted)

            # 2. Canonical JSON parity + CUE Tier-1 re-vet
            revet_lines = revet_models_against_tier1(ROOT, models)
            for idx, (orig_line, roundtrip_line) in enumerate(zip(cue_lines, revet_lines, strict=True)):
                self.assertEqual(
                    json.loads(orig_line),
                    json.loads(roundtrip_line),
                    f"Logical JSON drift on record {idx}",
                )
                self.assertEqual(
                    json.loads(roundtrip_line)["extra_buses_json"],
                    resolved_dicts[idx]["extra_buses_json"],
                    f"extra_buses_json byte drift on record {idx}",
                )
            self.assertEqual(
                models[0].extra_buses_json,
                '{"a_onewire":false,"m_qspi_octal":true,"z_lin_bus":true}',
            )

            # 3. Polars explicit pl.Schema + pl.Enum (zero inference) + Parquet snapshot round-trip
            df = to_polars_frame(models)
            self.assertEqual(df.schema, RESOLVED_ENTITY_POLARS_SCHEMA)
            self.assertEqual(df.schema["source_kind"], HWLEDGER_ENTITY_SOURCE_KIND_ENUM)
            self.assertEqual(df.schema["taxon"], HWLEDGER_ENTITY_TAXON_ENUM)
            self.assertEqual(df.schema["voltage_class"], HWLEDGER_ELECTRICAL_VOLTAGE_CLASS_ENUM)

            write_parquet_snapshot(
                df,
                parquet_path,
                ndjson_sha256=ndjson_sha,
                authority_revision=AUTHORITY_SHA,
            )

            pq_meta = pq.read_schema(parquet_path).metadata
            self.assertEqual(pq_meta[b"hwledger.semconv_schema_url"].decode("utf-8"), SCHEMA_URL)
            self.assertEqual(pq_meta[b"hwledger.ndjson_sha256"].decode("utf-8"), ndjson_sha)
            self.assertEqual(pq_meta[b"hwledger.authority_revision"].decode("utf-8"), AUTHORITY_SHA)
            self.assertEqual(json.loads(pq_meta[b"hwledger.qudt_units"]), {"nominal_v": "unit:V", "max_v": "unit:V"})

            df_back = pl.read_parquet(parquet_path)
            self.assertEqual(df_back.schema, RESOLVED_ENTITY_POLARS_SCHEMA)
            self.assertEqual(df_back.to_dicts(), df.to_dicts())

    def test_adversarial_pydantic_rejects_extra_fields_nan_and_bogus_enum(self) -> None:
        resolved = evaluate_batch_via_cue(
            ROOT,
            [
                {
                    "workbench": BENCH_24V,
                    "input": {
                        "schema_version": "hwledger.entity/v2",
                        "entity_id": "inv:adv-01",
                        "source_kind": "inventory",
                        "taxon": "sensor:imu",
                        "electrical": {"voltage_class": "elv_logic", "nominal_v": 3.3, "isolation": "none"},
                        "pkg": {"mount": "module_socket", "friction": "trivial", "potted": False},
                        "provenance": PROV,
                    },
                }
            ],
        )[0]

        # Extra field rejected (extra="forbid")
        extra_payload = dict(resolved, rogue_field="must_fail")
        with self.assertRaises(ValidationError):
            ResolvedHardwareEntity.model_validate(extra_payload)

        # NaN rejected (allow_inf_nan=False)
        nan_payload = json.loads(json.dumps(resolved))
        nan_payload["electrical"]["nominal_v"] = float("nan")
        with self.assertRaises(ValidationError):
            ResolvedHardwareEntity.model_validate(nan_payload)

        # Bogus enum rejected (Literal[...])
        enum_payload = json.loads(json.dumps(resolved))
        enum_payload["electrical"]["voltage_class"] = "BOGUS_VOLTAGE"
        with self.assertRaises(ValidationError):
            ResolvedHardwareEntity.model_validate(enum_payload)


if __name__ == "__main__":
    unittest.main(verbosity=2)
