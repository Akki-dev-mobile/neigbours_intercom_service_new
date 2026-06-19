#!/usr/bin/env bash
# Run the example app (this package has no lib/main.dart at the repo root).
set -euo pipefail
cd "$(dirname "$0")/example"
exec flutter run "$@"
