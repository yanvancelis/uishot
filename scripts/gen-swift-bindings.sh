#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"
export PATH="$HOME/.cargo/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

echo "▸ Compilando ps-ffi (release)…"
cargo build --manifest-path "$ROOT_DIR/Cargo.toml" -p ps-ffi --release --lib --bin uniffi-bindgen

LIB_PATH="$ROOT_DIR/target/release/libps_ffi.dylib"
OUT_DIR="$ROOT_DIR/target/uniffi-swift"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

echo "▸ Gerando bindings Swift via UniFFI…"
"$ROOT_DIR/target/release/uniffi-bindgen" generate \
  --library "$LIB_PATH" \
  --language swift \
  --out-dir "$OUT_DIR"

SWIFT_DIR="$ROOT_DIR/apps/macos/Sources/PrintStudioFFI"
C_DIR="$ROOT_DIR/apps/macos/Sources/CPrintStudioFFI"
rm -rf "$SWIFT_DIR" "$C_DIR"
mkdir -p "$SWIFT_DIR" "$C_DIR"

cp "$OUT_DIR"/*.swift "$SWIFT_DIR/"
cp "$OUT_DIR"/*.h "$C_DIR/"
cp "$OUT_DIR"/*.modulemap "$C_DIR/module.modulemap"

echo "✓ Bindings Swift gerados em apps/macos/Sources/{PrintStudioFFI,CPrintStudioFFI}"
