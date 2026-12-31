#!/usr/bin/env bash
set -euo pipefail

REPO="yanvancelis/uishot"
VERSION="${1:-latest}"
APP_NAME="uishot.app"
DEST_DIR="/Applications"
DEST_APP="$DEST_DIR/$APP_NAME"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Erro: este instalador suporta apenas macOS." >&2
  exit 1
fi

ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
  echo "Erro: apenas Apple Silicon (arm64) está empacotado atualmente (detectado: $ARCH)." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "▸ Baixando uishot ($VERSION) de $REPO…"

ZIP_PATH=""
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  if [ "$VERSION" = "latest" ]; then
    gh release download -R "$REPO" --pattern "uishot-*-macos-arm64.zip" --dir "$TMP_DIR"
  else
    gh release download "$VERSION" -R "$REPO" --pattern "uishot-*-macos-arm64.zip" --dir "$TMP_DIR"
  fi
  ZIP_PATH="$(find "$TMP_DIR" -maxdepth 1 -name "uishot-*-macos-arm64.zip" | head -n 1)"
else
  if [ "$VERSION" = "latest" ]; then
    URL="https://github.com/$REPO/releases/latest/download/uishot-v0.2.0-macos-arm64.zip"
    TAG="$(curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "https://api.github.com/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
    if [ -n "$TAG" ]; then
      URL="https://github.com/$REPO/releases/download/$TAG/uishot-${TAG}-macos-arm64.zip"
    fi
  else
    URL="https://github.com/$REPO/releases/download/$VERSION/uishot-${VERSION}-macos-arm64.zip"
  fi
  ZIP_PATH="$TMP_DIR/uishot-macos-arm64.zip"
  curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} -o "$ZIP_PATH" "$URL"
fi

if [ -z "$ZIP_PATH" ] || [ ! -f "$ZIP_PATH" ]; then
  echo "Erro: falha ao localizar o pacote baixado." >&2
  exit 1
fi

echo "▸ Instalando em $DEST_APP…"
rm -rf "$DEST_APP"
/usr/bin/ditto -xk "$ZIP_PATH" "$DEST_DIR"

# Remove eventual atributo de quarentena (build ainda sem Developer ID / notarização Apple).
xattr -cr "$DEST_APP" 2>/dev/null || true

echo "✓ uishot instalado em $DEST_APP"
echo "  Abra com: open \"$DEST_APP\""
