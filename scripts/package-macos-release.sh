#!/usr/bin/env bash
#
# Empacota os artefatos de uma release macOS arm64 a partir do app já montado
# em dist/uishot.app. O DMG é sempre regenerado.
#
# Gera, com os mesmos nomes das releases manuais:
#   dist/uishot-vX.Y.Z-macos-arm64.dmg
#   dist/uishot-vX.Y.Z-macos-arm64.zip
#   dist/uishot-cli-vX.Y.Z-macos-arm64.tar.gz
#   dist/SHA256SUMS.txt
#
# Uso:
#   scripts/package-macos-release.sh
#   scripts/package-macos-release.sh --build   # também chama build-macos-app.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/uishot.app"

die() {
  echo "Erro: $*" >&2
  exit 1
}

if [ "$(uname -s)" != "Darwin" ]; then
  die "o empacotamento da release só roda no macOS."
fi

ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
  die "apenas Apple Silicon (arm64) é empacotado (detectado: $ARCH)."
fi

if [ "${1:-}" = "--build" ] || [ ! -d "$APP_DIR" ]; then
  bash "$ROOT_DIR/scripts/build-macos-app.sh"
fi

[ -d "$APP_DIR" ] || die "$APP_DIR não encontrado. Rode scripts/build-macos-app.sh antes."

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_DIR/Contents/Info.plist")"
bash "$ROOT_DIR/scripts/check-release-version.sh" "$VERSION"

DMG_NAME="uishot-v${VERSION}-macos-${ARCH}.dmg"
ZIP_NAME="uishot-v${VERSION}-macos-${ARCH}.zip"
CLI_NAME="uishot-cli-v${VERSION}-macos-${ARCH}.tar.gz"
SUMS_NAME="SHA256SUMS.txt"

DMG_PATH="$DIST_DIR/$DMG_NAME"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
CLI_PATH="$DIST_DIR/$CLI_NAME"
SUMS_PATH="$DIST_DIR/$SUMS_NAME"

# Sempre regenera o DMG a partir do app recém-assinado, para não publicar um
# instalador antigo que tenha ficado em dist/.
rm -f "$DMG_PATH" "${DMG_PATH}.sha256"
bash "$ROOT_DIR/scripts/build-macos-dmg.sh"
[ -f "$DMG_PATH" ] || die "$DMG_PATH não foi gerado."

echo "▸ Verificando assinatura do app…"
codesign --verify --deep --strict "$APP_DIR"

echo "▸ Gerando ${ZIP_NAME}…"
rm -f "$ZIP_PATH"
# ditto --keepParent preserva o bundle e gera o mesmo layout das releases
# anteriores (uishot.app na raiz, com resource forks em __MACOSX).
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "▸ Compilando CLI (release)…"
cargo build --manifest-path "$ROOT_DIR/Cargo.toml" -p uishot-cli --release --locked
CLI_BIN="$ROOT_DIR/target/release/uishot"
[ -x "$CLI_BIN" ] || die "binário da CLI não encontrado em $CLI_BIN"

CLI_STAGE="$(mktemp -d)"
cleanup() {
  rm -rf "$CLI_STAGE"
}
trap cleanup EXIT
cp "$CLI_BIN" "$CLI_STAGE/uishot"
chmod +x "$CLI_STAGE/uishot"
# Assinatura ad-hoc do binário da CLI, no mesmo espírito do app sem Developer ID.
codesign --force --sign - "$CLI_STAGE/uishot"
codesign --verify --strict "$CLI_STAGE/uishot"

echo "▸ Gerando ${CLI_NAME}…"
rm -f "$CLI_PATH"
tar -C "$CLI_STAGE" -czf "$CLI_PATH" uishot

echo "▸ Gerando ${SUMS_NAME}…"
(
  cd "$DIST_DIR"
  # Dois espaços entre o hash e o nome, no formato que install.sh e o
  # AppUpdater já leem. A ordem replica a da v0.3.0: DMG, ZIP, CLI.
  shasum -a 256 "$DMG_NAME" "$ZIP_NAME" "$CLI_NAME" > "$SUMS_NAME"
)

echo "▸ Conferindo SHA256SUMS…"
(
  cd "$DIST_DIR"
  shasum -a 256 -c "$SUMS_NAME"
)

echo "✓ Artefatos da release v${VERSION}:"
ls -lh "$DMG_PATH" "$ZIP_PATH" "$CLI_PATH" "$SUMS_PATH"
