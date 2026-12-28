#!/usr/bin/env bash
# Standalone Phase-A qualification gate for github.com/fatb4f/hwledger (HW-G0..HW-G5).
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

CUE_VERSION_OUT="$("${CUE_BIN}" version 2>&1)"
if ! printf '%s\n' "${CUE_VERSION_OUT}" | grep -Eq 'CUE language version v0\.(19|[2-9][0-9])\.'; then
  printf 'ERROR: CUE v0.19.0+ required (resolved %s).\n%s\n' "${CUE_BIN}" "${CUE_VERSION_OUT}" >&2
  exit 1
fi
if [[ "${CUE_ALLOW_UNPINNED_V19:-0}" != "1" ]]; then
  if ! printf '%s\n' "${CUE_VERSION_OUT}" | grep -Fxq -- "cue version ${CUE_MODULE_VERSION}" \
    && ! printf '%s\n' "${CUE_VERSION_OUT}" | grep -Eq "^[[:space:]]*vcs\.revision[[:space:]]+${CUE_COMMIT_SHA}[[:space:]]*$"; then
    printf 'ERROR: CUE binary does not match pinned master build %s (commit %s).\n' \
      "${CUE_MODULE_VERSION}" "${CUE_COMMIT_SHA}" >&2
    printf 'Run: bash scripts/install_cue_master.sh\n' >&2
    exit 1
  fi
fi

printf '\n== HW-G0 / HW-G1 / HW-G5: agy-admin governance & Weaver V2 gates ==\n'
bash scripts/validate_agy_gates.sh

printf '\n== HW-G2: CUE v0.19.0 Tier-1/Tier-2 contracts & CBF qualification battery ==\n'
"${CUE_BIN}" fmt --check ./...
"${CUE_BIN}" vet ./schema/tier1 ./schema/tier2 ./contracts/governance
"${CUE_BIN}" vet ./cue.mod/gen/hwledger_semconv/semconv_gen.cue
uv run --frozen python tests/cue_cbf_battery.py

printf '\n== HW-G3: Tier-1 JSON Schema -> Pydantic v2 StrictWireModel codegen parity ==\n'
uv run --frozen --group codegen python scripts/generate_models.py --check

printf '\n== HW-G4a: Phase-A 3-way polyglot round-trip (CUE -> NDJSON -> Pydantic -> CUE -> Polars/Parquet) ==\n'
uv run --frozen python -m unittest -v tests/test_roundtrip_hw_g4a.py

printf '\nAll hwledger Phase-A validation gates (HW-G0..HW-G5) passed.\n'
