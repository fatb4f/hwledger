# `hwledger`

Contract-first hardware inventory, salvage triage, workbench capability entailment, and BOM allocation ledger with closed-loop Control Barrier Functions (CBFs).

## Architecture (Phase A — Active)

- **Governance (`HW-G0`)**: `agy-admin-golang` (`63a3be1`, `basic_workflow` contracts) enforcing `.agents/agy-admin.cue`, repository tree hygiene (blocking private `inventory/` / `state/` commits), worktree topology, workflow envelopes, CI merge readiness, and OTel GenAI span redaction.
- **Telemetry & Ontology (`HW-G1`, `HW-G5`)**: OpenTelemetry Weaver `v0.30.0` V2 registry under the custom `hwledger.*` namespace (avoiding upstream OTel `hw.*` collisions) with `strict_enums.rego` elevating `undefined_enum_variant` to `violation` in `live-check --v2`.
- **Two-Tier CUE `v0.19.0` Contracts (`HW-G2`)**:
  - **Tier 1 (`schema/tier1/contracts.cue`)**: flat closed structural structs with `!` required markers exported cleanly to JSON Schema Draft 2020-12.
  - **Tier 2 (`schema/tier2/entailment.cue`)**: concrete evaluator enforcing universal `max_safe_voltage_v >= _effV`, `max_v`-first IEC 61140 voltage ceilings (`5.5 / 60 / 120 / 480 / 1000 V`), unified `_hvExposure = _isHV && (!_isIsolated || _isSalvage)` across `h_hv` and `h_rework`, nanosecond UTC `hv_cert_expires_at` expiry enforcement, `source_kind`-gated `instant_skip`, and universal `admitted <=> margin >= 0`.
- **Python / Pydantic v2 / Polars Pipeline (`HW-G3`, `HW-G4a`)**: `scripts/generate_models.py` derives `py/hwledger/models.py` (`StrictWireModel`, `extra="forbid"`, `allow_inf_nan=False`) from Tier-1 JSON Schema via `uv.lock`-pinned `datamodel-code-generator`; `py/hwledger/pipeline.py` executes the deterministic 3-way round-trip (`Fixture JSON -> CUE Tier-2 -> NDJSON -> Pydantic v2 -> CUE Tier-1 re-vet -> Polars pl.Enum -> Parquet`).

## Sibling Bridge (`github.com/fatb4f/monitor`)

`hwledger` connects to `github.com/fatb4f/monitor` (pinned authority baseline `4833279d1665f0560784954b086bc5d8028517d8`) through SHA-256 provenance references (`external_refs`, `provider_ref`, `input_sha256`), keeping private bench state out of Git under `$XDG_STATE_HOME/hwledger/`.

## Deferred Milestone (Phase B)

When physical hardware probes (`probe-rs`, USB/SPI JEDEC ID readers) are introduced, Phase B adds:
- Weaver V2 Rust ontology projection (`semconv/templates/registry/rust/` -> `gen/hw_ontology.rs` formatted via `rustfmt`).
- Pinned Rust workspace crate (`Cargo.lock`, `hwledger-core` with `#[serde(deny_unknown_fields)]`, `FiniteNonNegF64`, `BTreeMap<ExtraBusKey, bool>`).
- Promotion of `HW-G4a` (3-way round-trip) to full 4-way `HW-G4` (`Rust serde -> CUE Tier-2 -> NDJSON -> Pydantic v2 -> Polars/Parquet`).

## Running Validation

```bash
# Install pinned CUE v0.19.0 master binary if not yet installed
bash scripts/install_cue_master.sh

# Run full HW-G0..HW-G5 qualification suite
bash scripts/validate.sh
```
