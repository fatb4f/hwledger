// Positive & boundary Tier-2 CBF qualification cases for HW-G2.
package cases

import (
	e "github.com/fatb4f/hwledger/schema/tier2:hwentail"
)

_prov: {
	source_kind:        "manual_bench"
	collector_id:       "bench-audit"
	collected_at:       "2026-12-27T12:00:00Z"
	authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
	input_sha256:       "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	confidence:         0.95
	coverage_gaps:      []
}

_bench24: {
	schema_version:     "hwledger.workbench-profile/v2"
	workbench_id:       "home-24v"
	label:              "24V ELV bench"
	caps:               {multimeter: true, soldering_iron: true, esd_mat: true, swd_jtag_debugger: true}
	max_safe_voltage_v: 24
	hv_certified:       false
}

_bench300_meter: {
	schema_version:     "hwledger.workbench-profile/v2"
	workbench_id:       "home-300v-iso"
	label:              "300V CAT-III meter-only bench"
	caps:               {multimeter: true}
	max_safe_voltage_v: 300
	hv_certified:       false
}

_bench300_nometer: {
	schema_version:     "hwledger.workbench-profile/v2"
	workbench_id:       "home-300v-bare"
	label:              "300V bare bench"
	caps:               {}
	max_safe_voltage_v: 300
	hv_certified:       false
}

_bench_hv_valid: {
	schema_version:     "hwledger.workbench-profile/v2"
	workbench_id:       "hv-lab-valid"
	label:              "Certified HV lab"
	caps:               {multimeter: true, soldering_iron: true, hv_isolation_xfmr: true, hv_diff_probe: true}
	max_safe_voltage_v: 500
	hv_certified:       true
	hv_cert_expires_at: "2027-06-01T00:00:00Z"
}

_bench_hv_expired: {
	schema_version:     "hwledger.workbench-profile/v2"
	workbench_id:       "hv-lab-expired"
	label:              "Expired HV lab"
	caps:               {multimeter: true, soldering_iron: true, hv_isolation_xfmr: true, hv_diff_probe: true}
	max_safe_voltage_v: 500
	hv_certified:       true
	hv_cert_expires_at: "2026-12-01T00:00:00Z"
}

_bench_hv_frac_expired: {
	schema_version:     "hwledger.workbench-profile/v2"
	workbench_id:       "hv-lab-frac"
	label:              "Sub-second expired HV lab"
	caps:               {multimeter: true, soldering_iron: true, hv_isolation_xfmr: true, hv_diff_probe: true}
	max_safe_voltage_v: 500
	hv_certified:       true
	hv_cert_expires_at: "2026-12-27T12:00:00Z"
}

_bench_1000v_hv: {
	schema_version:     "hwledger.workbench-profile/v2"
	workbench_id:       "hv-lab-1kv"
	label:              "1kV Certified HV lab"
	caps:               {multimeter: true, soldering_iron: true, hv_isolation_xfmr: true, hv_diff_probe: true}
	max_safe_voltage_v: 1000
	hv_certified:       true
	hv_cert_expires_at: "2027-06-01T00:00:00Z"
}

results: {
	case1a_lv_overvoltage: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:lv-dc-01"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "lv_dc", isolation: "functional"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case1b_elv_power_overvoltage: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:elv-48v-01"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "elv_power", nominal_v: 48, isolation: "functional"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case1c_exact_boundary: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:elv-24v-01"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "elv_power", nominal_v: 24, isolation: "functional"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case2a_isolated_inventory: (e.#ResolveAgainstWorkbench & {
		workbench: _bench300_meter
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:psu-iso-01"
			source_kind:    "inventory"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", nominal_v: 120, isolation: "reinforced"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: true}
			provenance:     _prov
		}
	}).resolved

	case2b_isolated_salvage: (e.#ResolveAgainstWorkbench & {
		workbench: _bench300_meter
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "salv:psu-iso-01"
			source_kind:    "salvage_donor"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", nominal_v: 120, isolation: "reinforced"}
			pkg:            {mount: "tht", friction: "moderate", potted: false}
			provenance:     _prov
		}
	}).resolved

	case2c_isolated_no_meter: (e.#ResolveAgainstWorkbench & {
		workbench: _bench300_nometer
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:psu-iso-02"
			source_kind:    "inventory"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", nominal_v: 120, isolation: "reinforced"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case3a_max_v_triggers_hv: (e.#ResolveAgainstWorkbench & {
		workbench: _bench300_meter
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:surge-200v"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "elv_power", nominal_v: 48, max_v: 200, isolation: "functional"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case3b_max_v_overvoltage: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:surge-200v-2"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "elv_power", nominal_v: 48, max_v: 200, isolation: "functional"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case3c_omit_elv_logic: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:omit-logic"
			source_kind:    "inventory"
			taxon:          "sensor:imu"
			electrical:     {voltage_class: "elv_logic", isolation: "none"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case3d_omit_elv_power: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:omit-elv-pwr"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "elv_power", isolation: "functional"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case3e_omit_mains_ac: (e.#ResolveAgainstWorkbench & {
		workbench: _bench_hv_valid
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:omit-mains"
			source_kind:    "inventory"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", isolation: "basic"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case3f_omit_hv_dc_bus_500v_bench: (e.#ResolveAgainstWorkbench & {
		workbench: _bench_hv_valid
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:omit-hvdc-500"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "hv_dc_bus", isolation: "basic"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case3g_omit_hv_dc_bus_1kv_bench: (e.#ResolveAgainstWorkbench & {
		workbench: _bench_1000v_hv
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:omit-hvdc-1kv"
			source_kind:    "inventory"
			taxon:          "power:dc_dc_conv"
			electrical:     {voltage_class: "hv_dc_bus", isolation: "basic"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance:     _prov
		}
	}).resolved

	case4a_expired_cert: (e.#ResolveAgainstWorkbench & {
		workbench: _bench_hv_expired
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "salv:hv-exp-01"
			source_kind:    "salvage_donor"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", nominal_v: 240, isolation: "basic"}
			pkg:            {mount: "tht", friction: "moderate", potted: false}
			provenance:     _prov
		}
	}).resolved

	case4b_valid_cert: (e.#ResolveAgainstWorkbench & {
		workbench: _bench_hv_valid
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "salv:hv-ok-01"
			source_kind:    "salvage_donor"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", nominal_v: 240, isolation: "basic"}
			pkg:            {mount: "tht", friction: "moderate", potted: false}
			provenance:     _prov
		}
	}).resolved

	case4c_eval_after_expiry: (e.#ResolveAgainstWorkbench & {
		workbench:    _bench_hv_valid
		evaluated_at: "2027-06-01T00:00:00.000000001Z"
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "salv:hv-eval-exp"
			source_kind:    "salvage_donor"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", nominal_v: 240, isolation: "basic"}
			pkg:            {mount: "tht", friction: "moderate", potted: false}
			provenance:     _prov
		}
	}).resolved

	case4d_frac_second_expired: (e.#ResolveAgainstWorkbench & {
		workbench:    _bench_hv_frac_expired
		evaluated_at: "2026-12-27T12:00:00.5Z"
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "salv:hv-frac-exp"
			source_kind:    "salvage_donor"
			taxon:          "power:ac_dc_psu"
			electrical:     {voltage_class: "mains_ac", nominal_v: 240, isolation: "basic"}
			pkg:            {mount: "tht", friction: "moderate", potted: false}
			provenance:     _prov
		}
	}).resolved

	case5_safety_gap: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:gap-01"
			source_kind:    "inventory"
			taxon:          "sensor:imu"
			electrical:     {voltage_class: "elv_logic", nominal_v: 3.3, isolation: "none"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			provenance: {
				source_kind:        "manual_bench"
				collector_id:       "bench-audit"
				collected_at:       "2026-12-27T12:00:00Z"
				authority_revision: "4833279d1665f0560784954b086bc5d8028517d8"
				input_sha256:       "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
				confidence:         0.5
				coverage_gaps:      [{field: "electrical.isolation", reason: "unverified", invalidates_safety: true}]
			}
		}
	}).resolved

	case6_sorted_extra_buses_and_mcu_caps: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "inv:stm32g431-01"
			source_kind:    "inventory"
			taxon:          "silicon:mcu"
			archetype:      "motor-control-mcu"
			electrical:     {voltage_class: "elv_logic", nominal_v: 3.3, max_v: 3.6, isolation: "none"}
			pkg:            {mount: "smd_gullwing", friction: "moderate", potted: false, pitch_mm: 0.5, package_code: "LQFP48"}
			buses: {
				known: {swd: true, i2c: true, uart: false}
				extra: {z_lin_bus: true, a_onewire: false, m_qspi_octal: true}
			}
			provenance: _prov
		}
	}).resolved

	case7_oss_nda_universal_skip: (e.#ResolveAgainstWorkbench & {
		workbench: _bench24
		input: {
			schema_version: "hwledger.entity/v2"
			entity_id:      "oss:nda-board-01"
			source_kind:    "oss_project"
			taxon:          "silicon:mcu"
			electrical:     {voltage_class: "elv_logic", nominal_v: 3.3, isolation: "none"}
			pkg:            {mount: "module_socket", friction: "trivial", potted: false}
			oss:            {repo_url: "https://example.org/nda-hw", license: "LicenseRef-Proprietary-NDA", doc_grade: "schematic_pdf"}
			provenance:     _prov
		}
	}).resolved
}

// Companion Tier-2 control-state validator smoke checks
valid_inventory: e.#ValidatedWorkbenchInventory & {
	schema_version:       "hwledger.workbench-inventory/v2"
	snapshot_id:          "20261228T120000Z"
	recorded_at:          "2026-12-28T12:00:00Z"
	primary_workbench_id: "home-24v"
	workbenches:          [_bench24, _bench_hv_valid]
	provenance:           _prov
}

valid_allocation_plan: e.#ValidatedAllocationPlan & {
	schema_version:     "hwledger.allocation-plan/v2"
	plan_id:            "plan:20261228-01"
	run_id:             "20261228T120000Z"
	created_at:         "2026-12-28T12:00:00Z"
	workbench_id:       "home-24v"
	inventory_snapshot: "20261228T120000Z"
	hysteresis:         {enter_threshold: 0.8, exit_threshold: 0.6, min_dwell_runs: 3}
	assignments: [
		{
			slot_id:            "slot.mcu.main"
			required_entity_id: "slot:mcu-01"
			assigned_entity_id: "inv:stm32g431-01"
			status:             "assigned"
			missing_bench_caps: []
			cbf_admitted:       true
			rationale:          "Direct inventory match within 24V ESD bench envelope."
		},
		{
			slot_id:            "slot.psu.hv"
			required_entity_id: "slot:hv-01"
			status:             "blocked_cbf"
			missing_bench_caps: ["hv_diff_probe", "hv_isolation_xfmr"]
			cbf_admitted:       false
			rationale:          "Blocked on 24V home bench; evaluate against hv-lab-valid."
		},
	]
	total_slots:       2
	filled_slots:      1
	substitution_hits: 0
	blocked_slots:     1
	provenance:        _prov
}

valid_salvage_audit: e.#ValidatedSalvageAuditRecord & {
	schema_version:       "hwledger.salvage-audit/v2"
	audit_id:             "audit:20261228-01"
	run_id:               "20261228T120000Z"
	audited_at:           "2026-12-28T12:00:00Z"
	entity_id:            "salv:hv-ok-01"
	workbench_id:         "hv-lab-valid"
	predicted_skip:       false
	predicted_reasons:    []
	observed_decision:    "harvested_ok"
	harvested_entity_ids: ["inv:pulled-mosfet-01"]
	rework_minutes:       18.5
	missing_bench_caps:   []
	cbf_admitted:         true
	provenance:           _prov
}
