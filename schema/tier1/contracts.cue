// Tier-1 flat closed structural contracts for github.com/fatb4f/hwledger.
// 100% exportable to JSON Schema Draft 2020-12 via `cue def ./schema/tier1 -e '<#Def>' --out jsonschema`.
// Every required wire field carries `!` so JSON Schema emits exact `required` arrays and `additionalProperties: false`.
package hwcontracts

#EntityID:    string & =~"^[a-z0-9][a-z0-9._:-]{2,127}$"
#WorkbenchID: string & =~"^[a-z0-9][a-z0-9-]{1,63}$"
#SlotID:      string & =~"^[a-z0-9][a-z0-9._-]{1,63}$"
#RunID:       string & =~"^[0-9]{8}T[0-9]{6}Z$"
#SHA256Hex:   string & =~"^[0-9a-f]{64}$"
#CommitSHA:   string & =~"^[0-9a-f]{40}$"
#NonBlank:    string & =~"[^[:space:]]"
#URL:         string & =~"^https?://[^[:space:]<>]+$"
#RFC3339UTC:  string & =~"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]{1,9})?Z$"
#ExtraBusKey: string & =~"^[a-z][a-z0-9_]{1,31}$"

#SourceKind:     "inventory" | "salvage_donor" | "oss_project" | "assembly_slot"
#AssetTaxon:     "silicon:mcu" | "silicon:fpga" | "silicon:pmic" | "power:poe_splitter" | "power:dc_dc_conv" | "power:ac_dc_psu" | "actuation:fan_bldc" | "sensor:imu" | "board:salvage_pcb"
#VoltageClass:   "elv_logic" | "elv_power" | "lv_dc" | "hv_dc_bus" | "mains_ac"
#IsolationClass: "none" | "functional" | "basic" | "reinforced" | "galvanic_verified"
#MountType:      "tht" | "smd_gullwing" | "smd_leadless" | "bga" | "module_socket" | "chassis_wire"
#ReworkFriction: "trivial" | "moderate" | "hard" | "destructive"
#SPDXLicense:    "MIT" | "Apache-2.0" | "BSD-3-Clause" | "GPL-3.0-only" | "CERN-OHL-S-2.0" | "CERN-OHL-P-2.0" | "OSHWA-Permissive" | "NOASSERTION" | "LicenseRef-Proprietary-NDA"
#DocGrade:       "black_box" | "pinout_probed" | "schematic_pdf" | "full_kicad_bom"
#BenchCapKey:    "multimeter" | "bench_psu" | "oscilloscope" | "logic_analyzer" | "soldering_iron" | "hot_air_rework" | "smd_qfn" | "bga_reball_station" | "hv_isolation_xfmr" | "hv_diff_probe" | "esd_mat" | "swd_jtag_debugger" | "can_transceiver" | "thermal_camera"
#SkipReason:     "salvage_potted" | "salvage_destructive_friction" | "oss_proprietary_nda"
#CBFName:        "h_hv" | "h_rework" | "h_salvage"

#KnownBuses: close({
	i2c?:              bool
	spi?:              bool
	uart?:             bool
	can?:              bool
	swd?:              bool
	jtag?:             bool
	usb?:              bool
	usb_c_pd?:         bool
	ethernet?:         bool
	rs485?:            bool
	soic8_flash_clip?: bool
})

#BusTraits: close({
	known!: #KnownBuses
	// Inline regex pattern constraint (not a #Def reference) so `cue def --out jsonschema`
	// emits `additionalProperties: false` + `patternProperties: { ...: { type: "boolean" } }`
	// instead of falling back to `additionalProperties: true`.
	extra?: [=~"^[a-z][a-z0-9_]{1,31}$"]: bool
})

#ElectricalSpec: close({
	voltage_class!: #VoltageClass
	nominal_v?:     number & >=0 & <=1000
	max_v?:         number & >=0 & <=1500
	max_current_a?: number & >=0 & <=500
	power_w?:       number & >=0 & <=20000
	isolation!:     #IsolationClass
})

#PackageSpec: close({
	mount!:        #MountType
	friction!:     #ReworkFriction
	potted!:       bool
	pitch_mm?:     number & >0 & <=50
	package_code?: #NonBlank
})

#OSSSpec: close({
	repo_url!:   #URL
	license!:    #SPDXLicense
	doc_grade!:  #DocGrade
	commit_sha?: #CommitSHA
	oshwa_uid?:  #NonBlank
})

#ExternalRef: close({
	kind!:   "spdx" | "dt_compatible" | "eclass_irdi" | "okh_manifest" | "purl" | "datasheet" | "monitor_signal" | "maker_provider" | "poc_candidate"
	ref_id!: #NonBlank
	uri?:    #URL
	digest?: #SHA256Hex
})

#CoverageGap: close({
	field!:              #NonBlank
	reason!:             #NonBlank
	invalidates_safety!: bool
})

#ObservationProvenance: close({
	source_kind!:        "manual_bench" | "rust_probe" | "datasheet_parse" | "monitor_handoff" | "salvage_teardown"
	collector_id!:       #NonBlank
	collected_at!:       #RFC3339UTC
	authority_revision!: #CommitSHA
	input_sha256!:       #SHA256Hex
	source_uri?:         #URL
	confidence!:         number & >=0 & <=1
	coverage_gaps!:      [...#CoverageGap]
})

#CBFVerdict: close({
	name!:     #CBFName
	admitted!: bool
	margin!:   number
	reason!:   #NonBlank
})

#HardwareEntityInput: close({
	schema_version!: "hwledger.entity/v2"
	entity_id!:      #EntityID
	source_kind!:    #SourceKind
	taxon!:          #AssetTaxon
	archetype?:      #NonBlank
	electrical!:     #ElectricalSpec
	pkg!:            #PackageSpec
	buses?:          #BusTraits
	oss?:            #OSSSpec
	external_refs?:  [...#ExternalRef]
	provenance!:     #ObservationProvenance
})

#ResolvedHardwareEntitySchema: close({
	schema_version!:      "hwledger.resolved-entity/v2"
	entity_id!:           #EntityID
	source_kind!:         #SourceKind
	taxon!:               #AssetTaxon
	archetype?:           #NonBlank
	electrical!:          #ElectricalSpec
	pkg!:                 #PackageSpec
	buses?:               #BusTraits
	oss?:                 #OSSSpec
	external_refs?:       [...#ExternalRef]
	provenance!:          #ObservationProvenance
	workbench_id!:        #WorkbenchID
	active_buses!:        [...string]
	extra_buses_json!:    string
	entailed_bench_caps!: [...#BenchCapKey]
	missing_bench_caps!:  [...#BenchCapKey]
	skip_reasons!:        [...#SkipReason]
	instant_skip!:        bool
	cbf_verdicts!: close({
		h_hv!:      #CBFVerdict & {name: "h_hv"}
		h_rework!:  #CBFVerdict & {name: "h_rework"}
		h_salvage!: #CBFVerdict & {name: "h_salvage"}
	})
	cbf_all_admitted!: bool
})

#WorkbenchCaps: close({
	multimeter?:         bool
	bench_psu?:          bool
	oscilloscope?:       bool
	logic_analyzer?:     bool
	soldering_iron?:     bool
	hot_air_rework?:     bool
	smd_qfn?:            bool
	bga_reball_station?: bool
	hv_isolation_xfmr?:  bool
	hv_diff_probe?:      bool
	esd_mat?:            bool
	swd_jtag_debugger?:  bool
	can_transceiver?:    bool
	thermal_camera?:     bool
})

#WorkbenchProfile: close({
	schema_version!:     "hwledger.workbench-profile/v2"
	workbench_id!:       #WorkbenchID
	label!:              #NonBlank
	caps!:               #WorkbenchCaps
	available_caps!:     [...#BenchCapKey]
	max_safe_voltage_v!: number & >=0 & <=1000
	hv_certified!:       bool
	hv_cert_expires_at?: #RFC3339UTC
	provider_ref?:       #NonBlank
})

#WorkbenchInventory: close({
	schema_version!:       "hwledger.workbench-inventory/v2"
	snapshot_id!:          #RunID
	recorded_at!:          #RFC3339UTC
	primary_workbench_id!: #WorkbenchID
	workbenches!:          [#WorkbenchProfile, ...#WorkbenchProfile]
	provenance!:           #ObservationProvenance
})

#InventoryRecord: close({
	schema_version!: "hwledger.inventory-record/v2"
	entity_id!:      #EntityID
	qty_on_hand!:    int & >=0
	qty_reserved!:   int & >=0
	bin_location!:   #NonBlank
	condition!:      "new" | "pulled_tested" | "pulled_untested" | "damaged"
	tested_status!:  "untested" | "bench_pass" | "bench_fail"
	updated_at!:     #RFC3339UTC
})

#HysteresisPolicy: close({
	enter_threshold!: number & >=0 & <=1
	exit_threshold!:  number & >=0 & <=1
	min_dwell_runs!:  int & >=1 & <=100
})

#AllocationAssignment: close({
	slot_id!:            #SlotID
	required_entity_id!: #EntityID
	assigned_entity_id?: #EntityID
	status!:             "assigned" | "substituted" | "blocked_cbf" | "blocked_missing_caps" | "unfilled"
	substitution_score?: number & >=0 & <=1
	missing_bench_caps!: [...#BenchCapKey]
	cbf_admitted!:       bool
	rationale!:          #NonBlank
})

#AllocationPlan: close({
	schema_version!:     "hwledger.allocation-plan/v2"
	plan_id!:            #EntityID
	run_id!:             #RunID
	created_at!:         #RFC3339UTC
	workbench_id!:       #WorkbenchID
	inventory_snapshot!: #RunID
	hysteresis!:         #HysteresisPolicy
	assignments!:        [#AllocationAssignment, ...#AllocationAssignment]
	total_slots!:        int & >=1
	filled_slots!:       int & >=0
	substitution_hits!:  int & >=0
	blocked_slots!:      int & >=0
	provenance!:         #ObservationProvenance
})

#SalvageAuditRecord: close({
	schema_version!:       "hwledger.salvage-audit/v2"
	audit_id!:             #EntityID
	run_id!:               #RunID
	audited_at!:           #RFC3339UTC
	entity_id!:            #EntityID
	workbench_id!:         #WorkbenchID
	predicted_skip!:       bool
	predicted_reasons!:    [...#SkipReason]
	observed_decision!:    "skipped_confirmed" | "harvested_ok" | "harvest_failed" | "aborted_safety"
	harvested_entity_ids!: [...#EntityID]
	rework_minutes?:       number & >=0
	missing_bench_caps!:   [...#BenchCapKey]
	cbf_admitted!:         bool
	notes?:                #NonBlank
	provenance!:           #ObservationProvenance
})

#RunTelemetryReceipt: close({
	schema_version!:     "hwledger.telemetry-receipt/v2"
	run_id!:             #RunID
	conversation_id!:    #NonBlank
	prompt_digest!:      #SHA256Hex
	surface!:            "cli" | "desktop" | "ci"
	semconv_schema_url!: #URL
	redaction_clean!:    true
	emitted_spans!:      [#NonBlank, ...#NonBlank]
	live_check_passed!:  bool
})

#ControlTickSnapshot: close({
	schema_version!:         "hwledger.control-tick/v2"
	run_id!:                 #RunID
	recorded_at!:            #RFC3339UTC
	workbench_id!:           #WorkbenchID
	conformance_ratio!:      number & >=0 & <=1
	entailment_coverage!:    number & >=0 & <=1
	substitution_hit_rate!:  number & >=0 & <=1
	salvage_skip_precision?: number & >=0 & <=1
	pipeline_latency_ms!:    number & >=0
	telemetry!:              #RunTelemetryReceipt
})
