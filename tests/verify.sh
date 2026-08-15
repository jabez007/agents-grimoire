#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

bash -n "$PROJECT_ROOT/setup.sh"
bash -n "$PROJECT_ROOT/tests/strand-weaver-smoke.sh"
bash -n "$PROJECT_ROOT/tests/setup-smoke.sh"

"$PROJECT_ROOT/tests/strand-weaver-smoke.sh"
"$PROJECT_ROOT/tests/setup-smoke.sh"

echo "verification: passed"
