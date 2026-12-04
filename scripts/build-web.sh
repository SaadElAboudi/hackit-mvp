#!/usr/bin/env bash
set -euo pipefail
# Build source, never deploy a stale committed Flutter bundle.
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
flutter_version="3.35.7"
if [[ -z "${API_BASE_URL:-}" || ! "$API_BASE_URL" =~ ^https?:// ]]; then
  echo 'API_BASE_URL must be an absolute http(s) URL' >&2
  exit 1
fi
if ! command -v flutter >/dev/null 2>&1; then
  sdk_dir="${TMPDIR:-/tmp}/hackit-flutter-${flutter_version}"
  if [[ ! -x "$sdk_dir/bin/flutter" ]]; then
    git clone --depth 1 --branch "$flutter_version" https://github.com/flutter/flutter.git "$sdk_dir"
  fi
  export PATH="$sdk_dir/bin:$PATH"
fi
cd "$project_dir/frontend_flutter"
flutter pub get --enforce-lockfile
flutter build web --release --base-href "${WEB_BASE_HREF:-/}" --dart-define="API_BASE_URL=${API_BASE_URL%/}"
