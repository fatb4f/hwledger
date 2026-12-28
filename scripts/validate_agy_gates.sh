#!/usr/bin/env bash
# Fail-closed governance and Weaver V2 gate runner for github.com/fatb4f/hwledger.
# Exercises agy-admin-golang@63a3be1 embedded CUE v0.18.1 gates (HW-G0) and
# OpenTelemetry Weaver v0.30.0 V2 check / codegen parity / live-check gates (HW-G1, HW-G5).
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
cd "${ROOT}"

# shellcheck source=scripts/cue_pin.env
source "${ROOT}/scripts/cue_pin.env"

for candidate_dir in \
  "${HOME}/.local/bin" \
  "${HOME}/.local/share/cargo/bin" \
  "${CARGO_HOME:+${CARGO_HOME}/bin}" \
  "${HOME}/.local/share/go/bin" \
  "${GOBIN:-}"; do
  if [[ -n "${candidate_dir}" && -d "${candidate_dir}" ]]; then
    case ":${PATH}:" in
      *":${candidate_dir}:"*) ;;
      *) PATH="${candidate_dir}:${PATH}" ;;
    esac
  fi
done

if [[ -n "${CUE_BIN:-}" ]]; then
  if [[ "${CUE_BIN}" == */* ]]; then
    cue_bin_dir="$(dirname "${CUE_BIN}")"
    if [[ -d "${cue_bin_dir}" ]]; then
      cue_bin_dir="$(cd "${cue_bin_dir}" && pwd)"
      if [[ "${PATH}" != "${cue_bin_dir}:"* && "${PATH}" != "${cue_bin_dir}" ]]; then
        PATH="${cue_bin_dir}:${PATH}"
      fi
    fi
  fi
  command -v "${CUE_BIN}" >/dev/null 2>&1 || {
    printf 'ERROR: CUE_BIN=%s is not executable.\n' "${CUE_BIN}" >&2
    exit 1
  }
else
  CUE_BIN="$(command -v cue)" || {
    printf 'ERROR: cue binary not found on PATH. Run: bash scripts/install_cue_master.sh\n' >&2
    exit 1
  }
fi
export PATH
export CUE_BIN

resolve_agy_admin() {
  if [[ -n "${AGY_ADMIN_BIN:-}" && -x "${AGY_ADMIN_BIN}" ]]; then
    printf '%s\n' "${AGY_ADMIN_BIN}"
    return 0
  fi
  if command -v agy-admin >/dev/null 2>&1; then
    command -v agy-admin
    return 0
  fi
  if [[ -x "${HOME}/.gemini/config/plugins/agy-admin/scripts/agy-admin.sh" ]]; then
    printf '%s\n' "${HOME}/.gemini/config/plugins/agy-admin/scripts/agy-admin.sh"
    return 0
  fi
  printf 'ERROR: agy-admin binary not found on PATH or plugin dir.\n' >&2
  return 1
}

resolve_weaver() {
  if [[ -n "${WEAVER_BIN:-}" && -x "${WEAVER_BIN}" ]]; then
    printf '%s\n' "${WEAVER_BIN}"
    return 0
  fi
  if command -v weaver >/dev/null 2>&1; then
    command -v weaver
    return 0
  fi
  printf 'ERROR: weaver binary not found on PATH or WEAVER_BIN.\n' >&2
  return 1
}

AGY_ADMIN_BIN="$(resolve_agy_admin)"
WEAVER_BIN="$(resolve_weaver)"
export AGY_ADMIN_BIN WEAVER_BIN

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

TREE_POLICY_JSON="${TMP_DIR}/hwledger-tree-policy.json"
GATE_POLICY_JSON="${TMP_DIR}/hwledger-check-gate-policy.json"
"${CUE_BIN}" export ./contracts/governance -e hwledgerTreePolicy --out json > "${TREE_POLICY_JSON}"
"${CUE_BIN}" export ./contracts/governance -e hwledgerCheckGatePolicy --out json > "${GATE_POLICY_JSON}"

FIXTURES="${ROOT}/contracts/governance/testdata"
PASSED=0
REJECTED=0

expect_pass() {
  local label="$1"
  shift
  local out
  if ! out="$("$@" 2>&1)"; then
    printf 'FAIL [expected pass] %s:\n%s\n' "${label}" "${out}" >&2
    exit 1
  fi
  PASSED=$((PASSED + 1))
}

expect_fail() {
  local label="$1"
  shift
  local out
  if out="$("$@" 2>&1)"; then
    printf 'FAIL [expected rejection] %s unexpectedly succeeded:\n%s\n' "${label}" "${out}" >&2
    exit 1
  fi
  REJECTED=$((REJECTED + 1))
}

# --- HW-G0: Workspace Policy, Tree Hygiene, Topology, Workflow, Merge & Span Redaction ---
expect_pass "HW-G0 workspace policy check" "${AGY_ADMIN_BIN}" policy check --workspace "${ROOT}"

BAD_WS="${TMP_DIR}/bad-ws"
mkdir -p "${BAD_WS}/.agents"
printf 'unknownGuardField: true\n' > "${BAD_WS}/.agents/agy-admin.cue"
expect_fail "HW-G0 adversarial unknown overlay key" "${AGY_ADMIN_BIN}" policy check --workspace "${BAD_WS}"

expect_pass "HW-G0 valid hwledger worktree seed" \
  "${AGY_ADMIN_BIN}" guard seed --input "${FIXTURES}/agy-seed-valid.json" --policy "${TREE_POLICY_JSON}"

python3 - "${FIXTURES}/agy-seed-valid.json" "${TMP_DIR}" <<'PY'
import copy, json, pathlib, sys
base = json.loads(pathlib.Path(sys.argv[1]).read_text())
out = pathlib.Path(sys.argv[2])

mutations = {
    "seed-dirty.json": lambda d: d["treeSnapshot"].__setitem__("untracked", ["scratch.tmp"]),
    "seed-secret.json": lambda d: d["treeSnapshot"]["entries"].append({"path": ".env.local", "kind": "file", "mode": "0600"}),
    "seed-private-inventory.json": lambda d: d["treeSnapshot"]["entries"].append({"path": "inventory/private-bench.json", "kind": "file", "mode": "0600"}),
    "seed-private-state.json": lambda d: d["treeSnapshot"]["entries"].append({"path": "state/leases.json", "kind": "file", "mode": "0600"}),
    "seed-host-plugins.json": lambda d: d["treeSnapshot"]["entries"].append({"path": ".agents/plugins.json", "kind": "file", "mode": "0644"}),
    "seed-disallowed-root.json": lambda d: d["treeSnapshot"]["entries"].append({"path": "rogue/file.txt", "kind": "file", "mode": "0644"}),
    "seed-worker-from-main.json": lambda d: (d.__setitem__("baseRef", "refs/heads/main"), d["treeSnapshot"].__setitem__("ref", "refs/heads/main")),
    "seed-unlocked-integration.json": lambda d: (d.__setitem__("baseRef", "refs/heads/main"), d["treeSnapshot"].__setitem__("ref", "refs/heads/main"), d.__setitem__("targetRole", "integration"), d.__setitem__("targetBranch", "integration/main"), d.__setitem__("locked", False)),
}
for name, fn in mutations.items():
    data = copy.deepcopy(base)
    fn(data)
    (out / name).write_text(json.dumps(data, indent=2) + "\n")
PY

for bad in seed-dirty.json seed-secret.json seed-private-inventory.json seed-private-state.json seed-host-plugins.json seed-disallowed-root.json seed-worker-from-main.json seed-unlocked-integration.json; do
  expect_fail "HW-G0 adversarial ${bad}" \
    "${AGY_ADMIN_BIN}" guard seed --input "${TMP_DIR}/${bad}" --policy "${TREE_POLICY_JSON}"
done

expect_pass "HW-G0 valid worktree topology" \
  "${AGY_ADMIN_BIN}" guard topology --input "${FIXTURES}/agy-topology-valid.json"

python3 - "${FIXTURES}/agy-topology-valid.json" "${TMP_DIR}" <<'PY'
import copy, json, pathlib, sys
base = json.loads(pathlib.Path(sys.argv[1]).read_text())
out = pathlib.Path(sys.argv[2])
unpruned = copy.deepcopy(base)
unpruned["worktrees"][2]["mergedIntoIntegration"] = True
(out / "topo-unpruned.json").write_text(json.dumps(unpruned, indent=2) + "\n")
PY
expect_fail "HW-G0 adversarial unpruned merged worker" \
  "${AGY_ADMIN_BIN}" guard topology --input "${TMP_DIR}/topo-unpruned.json"

expect_pass "HW-G0 valid basic workflow envelope" \
  "${AGY_ADMIN_BIN}" guard workflow --input "${FIXTURES}/agy-workflow-valid.json"
expect_pass "HW-G0 valid CI merge readiness (ALLOW_MERGE)" \
  "${AGY_ADMIN_BIN}" guard merge --input "${FIXTURES}/agy-ci-merge-valid.json" --policy "${GATE_POLICY_JSON}"

python3 - "${FIXTURES}/agy-workflow-valid.json" "${FIXTURES}/agy-ci-merge-valid.json" "${TMP_DIR}" <<'PY'
import copy, json, pathlib, sys
wf_base = json.loads(pathlib.Path(sys.argv[1]).read_text())
ci_base = json.loads(pathlib.Path(sys.argv[2]).read_text())
out = pathlib.Path(sys.argv[3])

wf_leak = copy.deepcopy(wf_base)
wf_leak["telemetrySpan"]["attributes"]["gen_ai.prompt"] = "raw leak"
(out / "wf-span-leak.json").write_text(json.dumps(wf_leak, indent=2) + "\n")

ci_draft = copy.deepcopy(ci_base)
ci_draft["workflow"]["pullRequest"]["draft"] = True
ci_draft["workflow"]["pullRequest"]["graphqlPR"]["isDraft"] = True
ci_draft["workflow"]["pullRequest"]["cliView"]["isDraft"] = True
(out / "ci-draft-hold.json").write_text(json.dumps(ci_draft, indent=2) + "\n")

ci_unredacted = copy.deepcopy(ci_base)
ci_unredacted["telemetry"]["redactionClean"] = False
(out / "ci-unredacted.json").write_text(json.dumps(ci_unredacted, indent=2) + "\n")
PY

expect_fail "HW-G0 adversarial workflow span leak" \
  "${AGY_ADMIN_BIN}" guard workflow --input "${TMP_DIR}/wf-span-leak.json"
expect_fail "HW-G0 adversarial draft PR hold" \
  "${AGY_ADMIN_BIN}" guard merge --input "${TMP_DIR}/ci-draft-hold.json" --policy "${GATE_POLICY_JSON}"
expect_fail "HW-G0 adversarial unredacted telemetry" \
  "${AGY_ADMIN_BIN}" guard merge --input "${TMP_DIR}/ci-unredacted.json" --policy "${GATE_POLICY_JSON}"

expect_pass "HW-G0 clean redacted span" \
  "${AGY_ADMIN_BIN}" guard span --input "${FIXTURES}/agy-span-clean.json" --redaction=true
expect_fail "HW-G0 adversarial gen_ai.prompt leak" \
  "${AGY_ADMIN_BIN}" guard span --input "${FIXTURES}/agy-span-leaky.json" --redaction=true

# --- HW-G1: Weaver V2 Registry Check & Codegen Parity (CUE + Polars pl.Enum) ---
expect_pass "HW-G1 Weaver V2 registry check (--future)" \
  "${WEAVER_BIN}" registry check --v2 --future -r "${ROOT}/semconv/model" --diagnostic-format json

GEN_CUE_DIR="${TMP_DIR}/gen_cue"
GEN_PY_DIR="${TMP_DIR}/gen_py"
mkdir -p "${GEN_CUE_DIR}" "${GEN_PY_DIR}"
expect_pass "HW-G1 Weaver V2 CUE generation" \
  "${WEAVER_BIN}" registry generate --v2 -r "${ROOT}/semconv/model" -t "${ROOT}/semconv/templates" cue "${GEN_CUE_DIR}"
"${CUE_BIN}" fmt "${GEN_CUE_DIR}/semconv_gen.cue"
expect_pass "HW-G1 CUE semconv_gen.cue parity" \
  diff -u "${ROOT}/cue.mod/gen/hwledger_semconv/semconv_gen.cue" "${GEN_CUE_DIR}/semconv_gen.cue"

expect_pass "HW-G1 Weaver V2 Polars generation" \
  "${WEAVER_BIN}" registry generate --v2 -r "${ROOT}/semconv/model" -t "${ROOT}/semconv/templates" polars "${GEN_PY_DIR}"
expect_pass "HW-G1 Polars polars_schema.py parity" \
  diff -u "${ROOT}/py/hwledger/polars_schema.py" "${GEN_PY_DIR}/polars_schema.py"

# --- HW-G5: Weaver V2 Live-Check with strict_enums.rego ---
LIVE_VALID="${TMP_DIR}/live-check-valid.out.json"
LIVE_VALID_ERR="${TMP_DIR}/live-check-valid.err"
if ! "${WEAVER_BIN}" registry live-check --v2 \
    --config "${ROOT}/semconv/live-check.weaver.toml" \
    -r "${ROOT}/semconv/model" \
    --advice-policies builtin://otel.rego \
    --advice-policies "${ROOT}/semconv/policies/live_check/strict_enums.rego" \
    --input-source "${ROOT}/semconv/testdata/live-check-valid.json" \
    --input-format json \
    --format json \
    --no-stream > "${LIVE_VALID}" 2> "${LIVE_VALID_ERR}"; then
  printf 'FAIL [expected pass] HW-G5 live-check valid:\n%s\n%s\n' \
    "$(cat "${LIVE_VALID_ERR}")" "$(cat "${LIVE_VALID}")" >&2
  exit 1
fi
expect_pass "HW-G5 live-check valid span assertions" python3 - "${LIVE_VALID}" <<'PY'
import json, pathlib, sys
r = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
stats = r["statistics"]
assert stats.get("seen_registry_spans", {}).get("hwledger.entailment.evaluate", 0) >= 1
assert stats.get("advice_level_counts", {}).get("violation", 0) == 0
assert not stats.get("seen_non_registry_attributes")
PY

LIVE_BAD="${TMP_DIR}/live-check-bad.out.json"
LIVE_BAD_ERR="${TMP_DIR}/live-check-bad.err"
if "${WEAVER_BIN}" registry live-check --v2 \
    --config "${ROOT}/semconv/live-check.weaver.toml" \
    -r "${ROOT}/semconv/model" \
    --advice-policies builtin://otel.rego \
    --advice-policies "${ROOT}/semconv/policies/live_check/strict_enums.rego" \
    --input-source "${ROOT}/semconv/testdata/live-check-invalid-enum.json" \
    --input-format json \
    --format json \
    --no-stream > "${LIVE_BAD}" 2> "${LIVE_BAD_ERR}"; then
  printf 'FAIL [expected rejection] HW-G5 invalid enum unexpectedly passed\n' >&2
  exit 1
fi
expect_pass "HW-G5 live-check bogus enum violation assertion" python3 - "${LIVE_BAD}" <<'PY'
import json, pathlib, sys
r = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
assert r["statistics"].get("advice_level_counts", {}).get("violation", 0) >= 1
found = False
for s in r.get("samples", []):
    sp = s.get("span")
    if not sp:
        continue
    for a in sp.get("attributes", []):
        for adv in a.get("live_check_result", {}).get("all_advice", []):
            ctx = adv.get("context") or {}
            if (
                adv.get("level") == "violation"
                and adv.get("id") == "undefined_enum_variant"
                and ctx.get("attribute_key") == "hwledger.electrical.voltage_class"
                and ctx.get("attribute_value") == "BOGUS_VOLTAGE"
            ):
                found = True
assert found, "expected undefined_enum_variant violation for BOGUS_VOLTAGE"
PY
REJECTED=$((REJECTED + 1))

printf 'HW-G0/G1/G5 governance & Weaver V2 gates passed: %d positive admissions, %d adversarial rejections.\n' "${PASSED}" "${REJECTED}"
