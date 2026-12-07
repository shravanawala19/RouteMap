#!/usr/bin/env bash
set -euo pipefail

if [ ! -d "flutter_sdk" ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 flutter_sdk
fi

export PATH="$PWD/flutter_sdk/bin:$PATH"
flutter config --enable-web
flutter pub get
flutter build web --release --pwa-strategy=none \
  --dart-define=FIREBASE_API_KEY="${FIREBASE_API_KEY:-}" \
  --dart-define=FIREBASE_APP_ID="${FIREBASE_APP_ID:-}" \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID="${FIREBASE_MESSAGING_SENDER_ID:-}" \
  --dart-define=FIREBASE_PROJECT_ID="${FIREBASE_PROJECT_ID:-}" \
  --dart-define=FIREBASE_AUTH_DOMAIN="${FIREBASE_AUTH_DOMAIN:-}"
