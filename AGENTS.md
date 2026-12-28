# `hwledger` Repository Instructions

Sibling polyglot hardware ledger and cyber-physical control repository paired with
`github.com/fatb4f/monitor` (initial authority bridge pinned at commit
`4833279d1665f0560784954b086bc5d8028517d8`).

## Normative Authority Model

Edit only the owning semantic authority; never hand-edit generated projections:

- **Vocabulary & Telemetry (Weaver V2 `hwledger.*`)**:
  - Authority: `semconv/model/manifest.yaml`, `semconv/model/hwledger.yaml`, `semconv/live-check.weaver.toml`, `semconv/policies/live_check/strict_enums.rego`
  - Generated projections: `cue.mod/gen/hwledger_semconv/semconv_gen.cue`, `py/hwledger/polars_schema.py`
- **Tier-1 Structural Contracts (CUE `v0.19.0`, JSON Schema Draft 2020-12 exportable)**:
  - Authority: `schema/tier1/contracts.cue`
  - Generated projections: `py/hwledger/models.py` (via `scripts/generate_models.py`, pinned `datamodel-code-generator` in `uv.lock`)
- **Tier-2 Entailment & Fail-Closed CBFs (CUE `v0.19.0`)**:
  - Authority: `schema/tier2/entailment.cue` (`#ValidatedWorkbenchProfile`, `#ValidatedEntityInput`, `#ResolveAgainstWorkbench`, `#ValidatedWorkbenchInventory`, `#ValidatedAllocationPlan`, `#ValidatedSalvageAuditRecord`)
- **Governance Policies (`agy-admin-golang` @ `63a3be1`, embedded CUE `v0.18.1` boundary)**:
  - `.agents/agy-admin.cue` (plain-literal `v0.18.1`-compatible overlay)
  - `contracts/governance/agy_tree_policy.cue`, `contracts/governance/agy_check_gate_policy.cue`

## Safety & Operational Guardrails

- **Universal CBF Sign Invariant**: Every `#CBFVerdict` (`h_hv`, `h_rework`, `h_salvage`) MUST satisfy `admitted <=> (margin >= 0)`.
- **Out-of-Git Private & Runtime State**: Physical bench inventory ($I_k, B_k$), allocation leases, and anti-windup state MUST live outside Git under `$XDG_STATE_HOME/hwledger/` (never commit `inventory/`, `state/`, or `*.parquet` dumps).
- **Never Duplicate CBF Logic**: Python/Polars/Rust layers consume CUE Tier-2 concrete verdicts; they never re-implement HV, rework, or salvage barriers.
- **No Unredacted GenAI Payloads**: Never emit `gen_ai.prompt`, `gen_ai.completion`, or `gen_ai.tool.call.arguments` on OTel spans.

## Validation

Run the full qualification gate (`HW-G0`..`HW-G5`) from the repository root:

```bash
bash scripts/validate.sh
```
