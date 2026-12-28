// Tier-2 concrete entailment, fail-closed Control Barrier Functions (v2.1),
// and control-loop state validators for github.com/fatb4f/hwledger.
package hwentail

import (
	"encoding/json"
	"list"
	"time"
	c "github.com/fatb4f/hwledger/schema/tier1:hwcontracts"
)

_knownBusKeys:  ["i2c", "spi", "uart", "can", "swd", "jtag", "usb", "usb_c_pd", "ethernet", "rs485", "soic8_flash_clip"]
_utcNanoLayout: "2006-01-02T15:04:05.000000000Z"

#ValidatedWorkbenchProfile: {
	let W = self
	c.#WorkbenchProfile...
	let _derivedCaps = list.SortStrings([for k, v in W.caps if v == true {k}])
	available_caps: _derivedCaps
	if W.hv_cert_expires_at != _|_ {
		_validHvCertExp: time.Parse(time.RFC3339Nano, W.hv_cert_expires_at)
	}
	if W.hv_certified == true {
		hv_cert_expires_at!: c.#RFC3339UTC
		_hvHasXfmr:          true & list.Contains(_derivedCaps, "hv_isolation_xfmr")
		_hvHasProbe:         true & list.Contains(_derivedCaps, "hv_diff_probe")
		_hvHasMeter:         true & list.Contains(_derivedCaps, "multimeter")
		_hvVoltage:          true & (W.max_safe_voltage_v >= 120)
	}
}

#ValidatedEntityInput: {
	let E = self
	c.#HardwareEntityInput...
	_validCollectedAt: time.Parse(time.RFC3339Nano, E.provenance.collected_at)

	if E.electrical.nominal_v != _|_ && E.electrical.max_v != _|_ {
		_maxGeNom: true & (E.electrical.max_v >= E.electrical.nominal_v)
	}
	if E.electrical.voltage_class == "elv_logic" && E.electrical.nominal_v != _|_ {
		_elvLogicV: true & (E.electrical.nominal_v <= 5.5)
	}
	if E.electrical.voltage_class == "elv_power" && E.electrical.nominal_v != _|_ {
		_elvPowerV: true & (E.electrical.nominal_v > 5.5 && E.electrical.nominal_v <= 60)
	}
	if E.electrical.voltage_class == "lv_dc" && E.electrical.nominal_v != _|_ {
		_lvDcV: true & (E.electrical.nominal_v > 60 && E.electrical.nominal_v <= 120)
	}
	if E.electrical.voltage_class == "hv_dc_bus" && E.electrical.nominal_v != _|_ {
		_hvDcV: true & (E.electrical.nominal_v > 120 && E.electrical.nominal_v <= 1000)
	}
	if E.electrical.voltage_class == "mains_ac" && E.electrical.nominal_v != _|_ {
		_mainsAcV: true & (E.electrical.nominal_v >= 100 && E.electrical.nominal_v <= 480)
	}
	let _inputIsHV = E.electrical.voltage_class == "mains_ac" || E.electrical.voltage_class == "hv_dc_bus" || (E.electrical.max_v != _|_ && E.electrical.max_v > 120)
	if E.source_kind == "assembly_slot" && _inputIsHV {
		_slotIsolated: true & (E.electrical.isolation != "none")
	}
	if E.source_kind == "oss_project" {
		oss!: c.#OSSSpec
	}
	if E.buses != _|_ {
		if E.buses.extra != _|_ {
			_noKnownShadow: [for k, _ in E.buses.extra {notKnown: false & list.Contains(_knownBusKeys, k)}]
		}
	}
}

#ResolveAgainstWorkbench: {
	input!:        #ValidatedEntityInput
	workbench!:    #ValidatedWorkbenchProfile
	evaluated_at?: c.#RFC3339UTC
	if evaluated_at != _|_ {
		_validEvaluatedAt: time.Parse(time.RFC3339Nano, evaluated_at)
	}
	let E = input
	let W = workbench

	let _knownBusActive = [if E.buses != _|_ for k, v in E.buses.known if v == true {k}]
	let _extraBusMap = {if E.buses != _|_ if E.buses.extra != _|_ {for k, v in E.buses.extra {(k): v}}}
	let _extraSortedKeys = list.SortStrings([for k, _ in _extraBusMap {k}])
	let _extraBusSorted = {for k in _extraSortedKeys {(k): _extraBusMap[k]}}
	let _activeBuses = list.SortStrings(list.Concat([
		_knownBusActive,
		[for k in _extraSortedKeys if _extraBusMap[k] == true {k}],
	]))

	// Conservative effective voltage: max_v > nominal_v > exact IEC 61140 class upper bound
	let _effV = [
		if E.electrical.max_v != _|_ {E.electrical.max_v},
		if E.electrical.max_v == _|_ && E.electrical.nominal_v != _|_ {E.electrical.nominal_v},
		if E.electrical.max_v == _|_ && E.electrical.nominal_v == _|_ && E.electrical.voltage_class == "elv_logic" {5.5},
		if E.electrical.max_v == _|_ && E.electrical.nominal_v == _|_ && E.electrical.voltage_class == "elv_power" {60},
		if E.electrical.max_v == _|_ && E.electrical.nominal_v == _|_ && E.electrical.voltage_class == "lv_dc" {120},
		if E.electrical.max_v == _|_ && E.electrical.nominal_v == _|_ && E.electrical.voltage_class == "hv_dc_bus" {1000},
		if E.electrical.max_v == _|_ && E.electrical.nominal_v == _|_ && E.electrical.voltage_class == "mains_ac" {480},
	][0]

	let _isSalvage = E.source_kind == "salvage_donor"
	let _isHV = E.electrical.voltage_class == "mains_ac" || E.electrical.voltage_class == "hv_dc_bus" || _effV > 120
	let _isIsolated = E.electrical.isolation == "reinforced" || E.electrical.isolation == "galvanic_verified"

	// Exposed HV (unisolated HV OR any HV salvage teardown) consistently entails HV tools in both h_hv and h_rework
	let _hvExposure = _isHV && (!_isIsolated || _isSalvage)
	let _hasSafetyGap = len([for g in E.provenance.coverage_gaps if g.invalidates_safety {g}]) > 0

	let _entailedRaw = list.Concat([
		["multimeter"],
		[if E.pkg.mount == "tht" || E.pkg.mount == "smd_gullwing" {"soldering_iron"}],
		[if E.pkg.mount == "smd_leadless" {"smd_qfn"}, if E.pkg.mount == "smd_leadless" {"hot_air_rework"}],
		[if E.pkg.mount == "bga" {"bga_reball_station"}, if E.pkg.mount == "bga" {"hot_air_rework"}],
		[if _hvExposure {"hv_isolation_xfmr"}, if _hvExposure {"hv_diff_probe"}],
		[if list.Contains(_activeBuses, "swd") || list.Contains(_activeBuses, "jtag") {"swd_jtag_debugger"}],
		[if list.Contains(_activeBuses, "can") {"can_transceiver"}],
		[if E.taxon == "silicon:mcu" || E.taxon == "silicon:fpga" || E.taxon == "silicon:pmic" {"esd_mat"}],
	])
	let _entailedCaps = list.SortStrings([for k, _ in {for x in _entailedRaw {(x): true}} {k}])
	let _missingCaps = list.SortStrings([for x in _entailedCaps if !list.Contains(W.available_caps, x) {x}])

	// Source-kind-gated instant_skip (NO `else`; NDA applies universally; potted/destructive applies to salvage_donor)
	let _ossNda = [if E.oss != _|_ if E.oss.license == "LicenseRef-Proprietary-NDA" {"oss_proprietary_nda"}]
	let _skipReasons = list.SortStrings(list.Concat([
		[if _isSalvage && E.pkg.potted {"salvage_potted"}],
		[if _isSalvage && E.pkg.friction == "destructive" {"salvage_destructive_friction"}],
		_ossNda,
	]))
	let _instantSkip = len(_skipReasons) > 0

	// Fixed-width UTC nanosecond normalization avoids raw RFC3339 'Z' > '.' fractional-second comparison bug
	let _evalTimeRaw = [
		if evaluated_at != _|_ {evaluated_at},
		if evaluated_at == _|_ {E.provenance.collected_at},
	][0]
	let _evalTimeOrd = time.FormatString(_utcNanoLayout, _evalTimeRaw)
	let _hvCertUnexpired = [
		if W.hv_cert_expires_at != _|_ {time.FormatString(_utcNanoLayout, W.hv_cert_expires_at) >= _evalTimeOrd},
		if W.hv_cert_expires_at == _|_ {false},
	][0]
	let _hvCertValid = W.hv_certified && _hvCertUnexpired

	// Universal bench voltage limit across ALL voltage classes guarantees admitted <=> margin >= 0
	let _withinBenchV = W.max_safe_voltage_v >= _effV
	let _hasMultimeter = list.Contains(W.available_caps, "multimeter")
	let _hvCapOK = list.Contains(W.available_caps, "hv_isolation_xfmr") && list.Contains(W.available_caps, "hv_diff_probe") && _hasMultimeter
	let _hvOK = !_hasSafetyGap && _withinBenchV && (!_hvExposure || (_hvCertValid && _hvCapOK)) && (!_isHV || _hvExposure || _hasMultimeter)
	let _reworkOK = len(_missingCaps) == 0 && !(_isSalvage && E.pkg.friction == "destructive")
	let _salvageOK = !_instantSkip && _hvOK && _reworkOK

	resolved: c.#ResolvedHardwareEntitySchema & {
		schema_version: "hwledger.resolved-entity/v2"
		entity_id:      E.entity_id
		source_kind:    E.source_kind
		taxon:          E.taxon
		if E.archetype != _|_ {archetype: E.archetype}
		electrical: E.electrical
		pkg:        E.pkg
		if E.buses != _|_ {buses: E.buses}
		if E.oss != _|_ {oss: E.oss}
		if E.external_refs != _|_ {external_refs: E.external_refs}
		provenance:          E.provenance
		workbench_id:        W.workbench_id
		active_buses:        _activeBuses
		extra_buses_json:    json.Marshal(_extraBusSorted)
		entailed_bench_caps: _entailedCaps
		missing_bench_caps:  _missingCaps
		skip_reasons:        _skipReasons
		instant_skip:        _instantSkip
		cbf_verdicts: {
			h_hv: {
				name:     "h_hv"
				admitted: _hvOK
				margin: [
					if _hvOK || !_withinBenchV {W.max_safe_voltage_v - _effV},
					if !_hvOK && _withinBenchV {-1 * (_effV + 1)},
				][0]
				reason: [
					if _hasSafetyGap {"safety_invalidating_coverage_gap_present"},
					if !_hasSafetyGap && !_withinBenchV {"exceeds_workbench_max_safe_voltage"},
					if !_hasSafetyGap && _withinBenchV && !_isHV {"elv_or_lv_within_safe_envelope"},
					if !_hasSafetyGap && _withinBenchV && _isHV && !_hvExposure && _hvOK {"hv_reinforced_or_galvanic_isolation_within_bench_voltage"},
					if !_hasSafetyGap && _withinBenchV && _isHV && !_hvExposure && !_hvOK {"hv_isolated_missing_multimeter"},
					if !_hasSafetyGap && _withinBenchV && _hvExposure && _hvOK {"hv_workbench_certified_and_equipped"},
					if !_hasSafetyGap && _withinBenchV && _hvExposure && !W.hv_certified {"hv_barrier_violated_workbench_not_hv_certified"},
					if !_hasSafetyGap && _withinBenchV && _hvExposure && W.hv_certified && !_hvCertUnexpired {"hv_barrier_violated_hv_cert_expired"},
					if !_hasSafetyGap && _withinBenchV && _hvExposure && _hvCertValid && !_hvCapOK {"hv_barrier_violated_missing_hv_bench_caps"},
				][0]
			}
			h_rework: {
				name:     "h_rework"
				admitted: _reworkOK
				margin: [
					if _reworkOK {1},
					if !_reworkOK && len(_missingCaps) > 0 {-1 * len(_missingCaps)},
					if !_reworkOK && len(_missingCaps) == 0 {-1},
				][0]
				reason: [
					if _reworkOK {"all_entailed_bench_caps_satisfied"},
					if !_reworkOK && len(_missingCaps) > 0 {"missing_entailed_workbench_capabilities"},
					if !_reworkOK && len(_missingCaps) == 0 {"destructive_rework_friction_on_salvage_donor"},
				][0]
			}
			h_salvage: {
				name:     "h_salvage"
				admitted: _salvageOK
				margin: [
					if _salvageOK {1},
					if !_salvageOK {-1},
				][0]
				reason: [
					if !_isSalvage && _salvageOK {"non_salvage_admitted"},
					if _isSalvage && _salvageOK {"salvage_donor_admitted_within_cbf_envelope"},
					if _instantSkip {"instant_skip_triggered_by_policy"},
					if !_instantSkip && !_salvageOK {"blocked_by_hv_or_rework_cbf"},
				][0]
			}
		}
		cbf_all_admitted: _hvOK && _reworkOK && _salvageOK
	}
}

#ValidatedWorkbenchInventory: {
	let I = self
	c.#WorkbenchInventory...
	_validRecordedAt: time.Parse(time.RFC3339Nano, I.recorded_at)
	workbenches:      [#ValidatedWorkbenchProfile, ...#ValidatedWorkbenchProfile]
	let _ids = [for wb in I.workbenches {wb.workbench_id}]
	_primaryExists: true & list.Contains(_ids, I.primary_workbench_id)
	let _uniqueCount = len({for id in _ids {(id): true}})
	_uniqueIds: true & (_uniqueCount == len(_ids))
}

#ValidatedAllocationPlan: {
	let P = self
	c.#AllocationPlan...
	_validCreatedAt: time.Parse(time.RFC3339Nano, P.created_at)
	// L3 strict hysteresis deadband prevents BOM/donor reassignment thrashing
	_strictDeadband: true & (P.hysteresis.exit_threshold < P.hysteresis.enter_threshold)

	_totalParity:   true & (P.total_slots == len(P.assignments))
	_filledParity:  true & (P.filled_slots == len([for a in P.assignments if a.status == "assigned" || a.status == "substituted" {a}]))
	_subParity:     true & (P.substitution_hits == len([for a in P.assignments if a.status == "substituted" {a}]))
	_blockedParity: true & (P.blocked_slots == len([for a in P.assignments if a.status == "blocked_cbf" || a.status == "blocked_missing_caps" {a}]))

	_assignmentGuards: [for a in P.assignments {
		if a.status == "assigned" || a.status == "substituted" {
			_admittedOK:   true & a.cbf_admitted
			_noMissingCap: true & (len(a.missing_bench_caps) == 0)
			_hasAssigned:  true & (a.assigned_entity_id != _|_)
		}
		if a.status == "substituted" {
			_hasScore: true & (a.substitution_score != _|_)
		}
	}]
}

#ValidatedSalvageAuditRecord: {
	let A = self
	c.#SalvageAuditRecord...
	_validAuditedAt: time.Parse(time.RFC3339Nano, A.audited_at)
	if A.observed_decision == "harvested_ok" {
		_harvestedAdmitted: true & A.cbf_admitted
		_harvestedNonEmpty: true & (len(A.harvested_entity_ids) > 0)
	}
	if A.predicted_skip == true {
		_hasPredictedReasons: true & (len(A.predicted_reasons) > 0)
	}
}
