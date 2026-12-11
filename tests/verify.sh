#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The tests run setup against a temporary HOME. A client profile variable from
# the calling shell, such as the PI_POLY_PROFILE that Poly exports, would point
# setup at a real profile instead.
unset CODEX_HOME PI_CODING_AGENT_DIR PI_POLY_PROFILE CLAUDE_CONFIG_DIR

bash -n "$PROJECT_ROOT/setup.sh"
bash -n "$PROJECT_ROOT/tests/strand-weaver-smoke.sh"
bash -n "$PROJECT_ROOT/tests/setup-smoke.sh"

"$PROJECT_ROOT/tests/strand-weaver-smoke.sh"
"$PROJECT_ROOT/tests/setup-smoke.sh"
python3 "$PROJECT_ROOT/tests/codex-permissions-smoke.py"
python3 "$PROJECT_ROOT/tests/prompt-hook-smoke.py"
python3 "$PROJECT_ROOT/tests/opencode-instructions-smoke.py"
python3 "$PROJECT_ROOT/tests/pi-serena-smoke.py"
python3 "$PROJECT_ROOT/tests/code-intelligence-smoke.py"
python3 "$PROJECT_ROOT/tests/skill-contract-smoke.py"
python3 "$PROJECT_ROOT/tests/skill-pilot-smoke.py"
python3 "$PROJECT_ROOT/tests/secret-scanner-smoke.py"
python3 "$PROJECT_ROOT/tests/security-tools-smoke.py"
python3 "$PROJECT_ROOT/tests/mempalace-smoke.py"
python3 "$PROJECT_ROOT/tests/mempalace-backport.py"
python3 "$PROJECT_ROOT/tests/tokeneconomizer-smoke.py"
python3 "$PROJECT_ROOT/tests/human-oversight-smoke.py"

echo "verification: passed"
