#!/usr/bin/env bash
set -euo pipefail
FLUTTER_VERSION=3.50.4
export FLUTTER_SUPPRESS_ANALYTICS=true
if ! command -v flutter >/dev/null 2>&1; then
  SDK_DIR="${TMPDIR:-/tmp}/finnora-flutter-$FLUTTER_VERSION"
  if [ ! -x "$SDK_DIR/bin/flutter" ]; then
    git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$SDK_DIR"
  fi
  export PATH="$SDK_DIR/bin:$PATH"
fi
: "${SUPABASE_URL:?SUPABASE_URL ausente}"
: "${SUPABASE_PUBLISHABLE_KEY:?SUPABASE_PUBLISHABLE_KEY ausente}"
APP_VERSION="$(awk '/^version:/{print $2;exit}' pubspec.yaml | cut -d+ -f1)"
: "${APP_VERSION:?Versao ausente no pubspec.yaml}"
flutter pub get --enforce-lockfile
flutter build web --release --no-web-resources-cdn --web-content-hash --dart-define="APP_VERSION=$APP_VERSION" --dart-define="SUPABASE_URL=$SUPABASE_URL" --dart-define="SUPABASE_PUBLISHABLE_KEY=$SUPABASE_PUBLISHABLE_KEY"

# Use the release identifier in the bootstrap request and cache namespace.
FULL_VERSION="$(awk '/^version:/{print $2;exit}' pubspec.yaml)"
sed -i "s/__FINNORA_BUILD__/$FULL_VERSION/g" build/web/index.html build/web/finnora-sw.js
