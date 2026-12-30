#!/usr/bin/env bash
# Runs every check that needs neither Xcode nor the network, and stops at the first failure.
set -u
root="$(cd "$(dirname "${BASH_SOURCE[0]:-${0}}")/.." && pwd)" || exit 2
cd "${root}" || exit 2

run() {
  echo "==> $*"
  "$@" || { echo "FAILED: $*" >&2; exit 1; }
}

run tools/run_python.sh tools/check_architecture.py
run tools/run_python.sh tools/check_agent_files.py
run tools/run_python.sh tools/check_comments.py check --base origin/dev
run tools/run_python.sh tools/check_account_state.py
run tools/run_python.sh tools/check_macos_sources.py
run tools/run_python.sh tools/check_privacy_manifests.py
run tools/run_python.sh tools/localization/check_keys.py
run tools/run_python.sh tools/localization/extension_keys.py
run tools/run_python.sh tools/generate_licenses.py --check
run tools/run_python.sh tools/generate_app_icon_previews.py --check
run tools/run_python.sh -m unittest discover -s tools -p 'test_*.py'
echo "All checks passed."
