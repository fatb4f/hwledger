#!/usr/bin/env python3
"""HW-G2 CUE v0.19.0 Tier-1/Tier-2 CBF qualification battery for github.com/fatb4f/hwledger.

Verifies:
1. All 20 positive/boundary Tier-2 CBF cases + universal `admitted <=> (margin >= 0)` invariant.
2. Companion Tier-2 state validators (`#ValidatedWorkbenchInventory`, `#ValidatedAllocationPlan`, `#ValidatedSalvageAuditRecord`).
3. Fail-closed negative `cue vet -c` rejections (missing/invalid cert dates, bad evaluated_at,
   unisolated HV assembly_slot via max_v, hysteresis deadband inversion, un-admitted allocation,
   known-bus shadow in extra, unknown extra fields).
4. Exact enum parity between Weaver V2 (`semconv/model/hwledger.yaml`) and Tier-1 CUE (`schema/tier1/contracts.cue`).
"""

from __future__ import annotations

import json
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
CUE_BIN = os.environ.get("CUE_BIN", "cue")


def run_cue(args: list[str], cwd: pathlib.Path = ROOT) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [CUE_BIN, *args],
        cwd=cwd,
        text=True,
        capture_output=True,
        check=False,
    )


def verify_positive_cases() -> int:
    vet = run_cue(["vet", "-c", "./tests/fixtures/cbf_cases.cue"])
    if vet.returncode != 0:
        raise SystemExit(f"cue vet -c cbf_cases.cue failed:\n{vet.stderr}")

    exp = run_cue(["export", "./tests/fixtures/cbf_cases.cue", "-e", "results"])
    if exp.returncode != 0:
        raise SystemExit(f"cue export cbf_cases.cue failed:\n{exp.stderr}")

    data = json.loads(exp.stdout)
    assert len(data) == 20, f"Expected 20 CBF cases, got {len(data)}"

    # Universal CBF sign invariant across every case and every barrier
    verdict_count = 0
    for name, res in data.items():
        verdicts = res["cbf_verdicts"]
        for cname, v in verdicts.items():
            verdict_count += 1
            assert v["admitted"] == (v["margin"] >= 0), (
                f"CBF sign invariant violated in {name}.{cname}: "
                f"admitted={v['admitted']} margin={v['margin']}"
            )
        assert res["cbf_all_admitted"] == all(v["admitted"] for v in verdicts.values()), (
            f"cbf_all_admitted mismatch in {name}"
        )

    # Bug 1: universal max_safe_voltage_v check across non-HV classes
    assert data["case1a_lv_overvoltage"]["cbf_verdicts"]["h_hv"] == {
        "name": "h_hv",
        "admitted": False,
        "margin": -96,
        "reason": "exceeds_workbench_max_safe_voltage",
    }
    assert data["case1b_elv_power_overvoltage"]["cbf_verdicts"]["h_hv"] == {
        "name": "h_hv",
        "admitted": False,
        "margin": -24,
        "reason": "exceeds_workbench_max_safe_voltage",
    }
    assert data["case1c_exact_boundary"]["cbf_verdicts"]["h_hv"]["admitted"] is True
    assert data["case1c_exact_boundary"]["cbf_verdicts"]["h_hv"]["margin"] == 0
    assert data["case1c_exact_boundary"]["cbf_all_admitted"] is True

    # Bug 2: unified _hvExposure across h_hv and h_rework
    assert data["case2a_isolated_inventory"]["cbf_all_admitted"] is True
    assert data["case2a_isolated_inventory"]["missing_bench_caps"] == []
    assert data["case2a_isolated_inventory"]["instant_skip"] is False

    assert data["case2b_isolated_salvage"]["cbf_verdicts"]["h_hv"]["admitted"] is False
    assert (
        data["case2b_isolated_salvage"]["cbf_verdicts"]["h_hv"]["reason"]
        == "hv_barrier_violated_workbench_not_hv_certified"
    )
    assert data["case2b_isolated_salvage"]["missing_bench_caps"] == [
        "hv_diff_probe",
        "hv_isolation_xfmr",
        "soldering_iron",
    ]
    assert data["case2b_isolated_salvage"]["cbf_all_admitted"] is False

    assert (
        data["case2c_isolated_no_meter"]["cbf_verdicts"]["h_hv"]["reason"]
        == "hv_isolated_missing_multimeter"
    )
    assert data["case2c_isolated_no_meter"]["cbf_all_admitted"] is False

    # Bug 3: max_v dominates nominal_v + exact IEC class upper bounds
    assert data["case3a_max_v_triggers_hv"]["cbf_verdicts"]["h_hv"]["admitted"] is False
    assert (
        data["case3a_max_v_triggers_hv"]["cbf_verdicts"]["h_hv"]["reason"]
        == "hv_barrier_violated_workbench_not_hv_certified"
    )
    assert data["case3a_max_v_triggers_hv"]["missing_bench_caps"] == [
        "hv_diff_probe",
        "hv_isolation_xfmr",
    ]
    assert data["case3b_max_v_overvoltage"]["cbf_verdicts"]["h_hv"]["margin"] == -176
    assert (
        data["case3b_max_v_overvoltage"]["cbf_verdicts"]["h_hv"]["reason"]
        == "exceeds_workbench_max_safe_voltage"
    )
    assert data["case3c_omit_elv_logic"]["cbf_verdicts"]["h_hv"]["margin"] == 18.5
    assert data["case3d_omit_elv_power"]["cbf_verdicts"]["h_hv"]["margin"] == -36
    assert data["case3e_omit_mains_ac"]["cbf_verdicts"]["h_hv"]["margin"] == 20
    assert data["case3e_omit_mains_ac"]["cbf_all_admitted"] is True
    assert data["case3f_omit_hv_dc_bus_500v_bench"]["cbf_verdicts"]["h_hv"]["margin"] == -500
    assert data["case3f_omit_hv_dc_bus_500v_bench"]["cbf_verdicts"]["h_hv"]["admitted"] is False
    assert data["case3g_omit_hv_dc_bus_1kv_bench"]["cbf_verdicts"]["h_hv"]["margin"] == 0
    assert data["case3g_omit_hv_dc_bus_1kv_bench"]["cbf_all_admitted"] is True

    # Bug 4: hv_cert_expires_at validation + nanosecond UTC comparison
    assert data["case4a_expired_cert"]["cbf_verdicts"]["h_hv"]["admitted"] is False
    assert (
        data["case4a_expired_cert"]["cbf_verdicts"]["h_hv"]["reason"]
        == "hv_barrier_violated_hv_cert_expired"
    )
    assert data["case4b_valid_cert"]["cbf_all_admitted"] is True
    assert data["case4c_eval_after_expiry"]["cbf_verdicts"]["h_hv"]["admitted"] is False
    assert (
        data["case4c_eval_after_expiry"]["cbf_verdicts"]["h_hv"]["reason"]
        == "hv_barrier_violated_hv_cert_expired"
    )
    assert data["case4d_frac_second_expired"]["cbf_verdicts"]["h_hv"]["admitted"] is False
    assert (
        data["case4d_frac_second_expired"]["cbf_verdicts"]["h_hv"]["reason"]
        == "hv_barrier_violated_hv_cert_expired"
    )

    # Coverage gap, sorted extra_buses_json, universal NDA skip
    assert data["case5_safety_gap"]["cbf_verdicts"]["h_hv"]["admitted"] is False
    assert (
        data["case5_safety_gap"]["cbf_verdicts"]["h_hv"]["reason"]
        == "safety_invalidating_coverage_gap_present"
    )
    c6 = data["case6_sorted_extra_buses_and_mcu_caps"]
    assert c6["cbf_all_admitted"] is True
    assert c6["extra_buses_json"] == '{"a_onewire":false,"m_qspi_octal":true,"z_lin_bus":true}'
    assert c6["active_buses"] == ["i2c", "m_qspi_octal", "swd", "z_lin_bus"]
    assert c6["entailed_bench_caps"] == [
        "esd_mat",
        "multimeter",
        "soldering_iron",
        "swd_jtag_debugger",
    ]
    assert data["case7_oss_nda_universal_skip"]["instant_skip"] is True
    assert data["case7_oss_nda_universal_skip"]["skip_reasons"] == ["oss_proprietary_nda"]
    assert data["case7_oss_nda_universal_skip"]["cbf_all_admitted"] is False

    return verdict_count


def verify_negative_cases() -> int:
    neg_fixtures: dict[str, str] = {
        "bad_cert_missing.cue": """
package neg
import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
wb: e.#ValidatedWorkbenchProfile & {
	schema_version: "hwledger.workbench-profile/v2"
	workbench_id: "bad-hv-1", label: "Missing cert expiry"
	caps: {multimeter: true, hv_isolation_xfmr: true, hv_diff_probe: true}
	max_safe_voltage_v: 400, hv_certified: true
}
""",
        "bad_cert_date.cue": """
package neg
import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
wb: e.#ValidatedWorkbenchProfile & {
	schema_version: "hwledger.workbench-profile/v2"
	workbench_id: "bad-hv-2", label: "Invalid calendar date"
	caps: {multimeter: true, hv_isolation_xfmr: true, hv_diff_probe: true}
	max_safe_voltage_v: 400, hv_certified: true
	hv_cert_expires_at: "2026-02-30T00:00:00Z"
}
""",
        "bad_eval_date.cue": """
package neg
import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
r: e.#ResolveAgainstWorkbench & {
	evaluated_at: "2026-02-30T00:00:00Z"
	workbench: {
		schema_version: "hwledger.workbench-profile/v2"
		workbench_id: "ok-24v", label: "ok", caps: {multimeter: true}
		max_safe_voltage_v: 24, hv_certified: false
	}
	input: {
		schema_version: "hwledger.entity/v2", entity_id: "inv:ok-01"
		source_kind: "inventory", taxon: "sensor:imu"
		electrical: {voltage_class: "elv_logic", nominal_v: 3.3, isolation: "none"}
		pkg: {mount: "module_socket", friction: "trivial", potted: false}
		provenance: {
			source_kind: "manual_bench", collector_id: "c", collected_at: "2026-12-27T12:00:00Z"
			authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
			input_sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
			confidence: 1.0, coverage_gaps: []
		}
	}
}
""",
        "bad_slot_max_v_unisolated.cue": """
package neg
import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
slot: e.#ValidatedEntityInput & {
	schema_version: "hwledger.entity/v2", entity_id: "slot:surge-01"
	source_kind: "assembly_slot", taxon: "power:dc_dc_conv"
	electrical: {voltage_class: "elv_power", nominal_v: 48, max_v: 200, isolation: "none"}
	pkg: {mount: "module_socket", friction: "trivial", potted: false}
	provenance: {
		source_kind: "manual_bench", collector_id: "c", collected_at: "2026-12-27T12:00:00Z"
		authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
		input_sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
		confidence: 1.0, coverage_gaps: []
	}
}
""",
        "bad_known_bus_shadow.cue": """
package neg
import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
ent: e.#ValidatedEntityInput & {
	schema_version: "hwledger.entity/v2", entity_id: "inv:shadow-01"
	source_kind: "inventory", taxon: "silicon:mcu"
	electrical: {voltage_class: "elv_logic", nominal_v: 3.3, isolation: "none"}
	pkg: {mount: "module_socket", friction: "trivial", potted: false}
	buses: {known: {i2c: true}, extra: {spi: true}}
	provenance: {
		source_kind: "manual_bench", collector_id: "c", collected_at: "2026-12-27T12:00:00Z"
		authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
		input_sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
		confidence: 1.0, coverage_gaps: []
	}
}
""",
        "bad_extra_unknown_field.cue": """
package neg
import c "github.com/fatb4f/hwledger/schema/tier1:hwcontracts"
ent: c.#HardwareEntityInput & {
	schema_version: "hwledger.entity/v2", entity_id: "inv:extra-01"
	source_kind: "inventory", taxon: "sensor:imu"
	electrical: {voltage_class: "elv_logic", nominal_v: 3.3, isolation: "none"}
	pkg: {mount: "module_socket", friction: "trivial", potted: false}
	rogue_field: "must_fail_closed"
	provenance: {
		source_kind: "manual_bench", collector_id: "c", collected_at: "2026-12-27T12:00:00Z"
		authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
		input_sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
		confidence: 1.0, coverage_gaps: []
	}
}
""",
        "bad_hysteresis_inverted.cue": """
package neg
import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
plan: e.#ValidatedAllocationPlan & {
	schema_version: "hwledger.allocation-plan/v2"
	plan_id: "plan:bad-01", run_id: "20261228T120000Z"
	created_at: "2026-12-28T12:00:00Z", workbench_id: "home-24v"
	inventory_snapshot: "20261228T120000Z"
	hysteresis: {enter_threshold: 0.5, exit_threshold: 0.8, min_dwell_runs: 2}
	assignments: [{
		slot_id: "slot.1", required_entity_id: "slot:1", status: "unfilled"
		missing_bench_caps: [], cbf_admitted: true, rationale: "test"
	}]
	total_slots: 1, filled_slots: 0, substitution_hits: 0, blocked_slots: 0
	provenance: {
		source_kind: "manual_bench", collector_id: "c", collected_at: "2026-12-27T12:00:00Z"
		authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
		input_sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
		confidence: 1.0, coverage_gaps: []
	}
}
""",
        "bad_assigned_not_admitted.cue": """
package neg
import e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
plan: e.#ValidatedAllocationPlan & {
	schema_version: "hwledger.allocation-plan/v2"
	plan_id: "plan:bad-02", run_id: "20261228T120000Z"
	created_at: "2026-12-28T12:00:00Z", workbench_id: "home-24v"
	inventory_snapshot: "20261228T120000Z"
	hysteresis: {enter_threshold: 0.8, exit_threshold: 0.5, min_dwell_runs: 2}
	assignments: [{
		slot_id: "slot.1", required_entity_id: "slot:1", assigned_entity_id: "inv:1"
		status: "assigned", missing_bench_caps: [], cbf_admitted: false, rationale: "unsafe"
	}]
	total_slots: 1, filled_slots: 1, substitution_hits: 0, blocked_slots: 0
	provenance: {
		source_kind: "manual_bench", collector_id: "c", collected_at: "2026-12-27T12:00:00Z"
		authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
		input_sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
		confidence: 1.0, coverage_gaps: []
	}
}
""",
    }

    with tempfile.TemporaryDirectory(prefix="hwledger-neg-", dir=ROOT) as tmpdir:
        tmp = pathlib.Path(tmpdir)
        for fname, content in neg_fixtures.items():
            fpath = tmp / fname
            fpath.write_text(content.lstrip(), encoding="utf-8")
            rel = "./" + fpath.relative_to(ROOT).as_posix()
            res = run_cue(["vet", "-c", rel])
            if res.returncode == 0:
                raise SystemExit(f"FAIL: adversarial fixture {fname} unexpectedly passed!")

    return len(neg_fixtures)


def verify_weaver_tier1_enum_parity() -> int:
    schema_proc = run_cue(
        ["def", "./schema/tier1", "-e", "#ResolvedHardwareEntitySchema", "--out", "jsonschema"]
    )
    if schema_proc.returncode != 0:
        raise SystemExit(f"cue def jsonschema failed:\n{schema_proc.stderr}")
    js = json.loads(schema_proc.stdout)
    defs = js.get("$defs", {})

    # Import generated Polars enum constants from Weaver to confirm 1-to-1 parity with Tier-1 CUE
    sys.path.insert(0, str(ROOT / "py"))
    import hwledger.polars_schema as ps  # noqa: PLC0415

    checks = [
        ("SourceKind", ps.HWLEDGER_ENTITY_SOURCE_KIND_ENUM),
        ("AssetTaxon", ps.HWLEDGER_ENTITY_TAXON_ENUM),
        ("VoltageClass", ps.HWLEDGER_ELECTRICAL_VOLTAGE_CLASS_ENUM),
        ("IsolationClass", ps.HWLEDGER_ELECTRICAL_ISOLATION_ENUM),
        ("MountType", ps.HWLEDGER_PKG_MOUNT_ENUM),
        ("ReworkFriction", ps.HWLEDGER_PKG_FRICTION_ENUM),
        ("SPDXLicense", ps.HWLEDGER_OSS_LICENSE_ENUM),
        ("DocGrade", ps.HWLEDGER_OSS_DOC_GRADE_ENUM),
        ("BenchCapKey", ps.HWLEDGER_WORKBENCH_CAP_ENUM),
        ("SkipReason", ps.HWLEDGER_CBF_SKIP_REASON_ENUM),
        ("CBFName", ps.HWLEDGER_CBF_NAME_ENUM),
    ]
    for def_name, pl_enum in checks:
        cue_vals = set(defs[def_name]["enum"])
        weaver_vals = set(pl_enum.categories.to_list())
        if cue_vals != weaver_vals:
            raise SystemExit(
                f"Enum drift on #{def_name}: Tier-1 CUE={sorted(cue_vals)} vs Weaver={sorted(weaver_vals)}"
            )
    return len(checks)


def main() -> None:
    verdict_count = verify_positive_cases()
    neg_count = verify_negative_cases()
    # Optional Polars parity check when polars is available in the active Python env
    parity_note = ""
    try:
        import polars  # noqa: F401, PLC0415
    except ImportError:
        parity_note = " (Polars enum parity deferred to uv venv check)"
    else:
        enum_count = verify_weaver_tier1_enum_parity()
        parity_note = f", {enum_count}/{enum_count} Weaver<->Tier-1 enum sets matched"

    print(
        f"HW-G2 CUE v0.19.0 CBF battery passed: 20 positive/boundary cases "
        f"({verdict_count}/{verdict_count} sign-invariant verdicts), "
        f"{neg_count} fail-closed rejections{parity_note}."
    )


if __name__ == "__main__":
    main()
