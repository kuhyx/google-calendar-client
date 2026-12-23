#!/bin/bash
# Build the version for a web page: no Google, all of it in the visitor's
# browser. Called by utils/site_app/publish.py, which sets SITE_BASE.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter build web --release --csp --no-web-resources-cdn --no-source-maps \
    --no-wasm-dry-run --base-href "${SITE_BASE:-/}" \
    --dart-define=SITE_APP=true -o build/site
# The engine's own map comes along even so.
find build/site -name '*.map' -delete
