#!/usr/bin/env bash
#
# Instala o uishot.app em /Applications a partir de uma release do GitHub.
#
# Uso:
#   install.sh             # instala a release mais recente
#   install.sh v0.3.1      # instala uma versão específica
#
# O pacote é verificado contra o SHA256SUMS.txt da própria release antes de
# qualquer alteração no sistema. O app já instalado só é substituído depois que
# a nova versão foi baixada, verificada e extraída com sucesso.
#
# Variáveis opcionais:
#   GITHUB_TOKEN          evita o limite de requisições anônimas da API do GitHub.
#   UISHOT_INSTALL_DIR    diretório de destino (padrão: /Applications).
#   UISHOT_API_URL        substitui a URL da API "latest" (uso em testes).
#   UISHOT_DOWNLOAD_BASE  substitui a base de download das releases (uso em testes).
set -euo pipefail

REPO="yanvancelis/uishot"
VERSION="${1:-latest}"
APP_NAME="uishot.app"
DEST_DIR="${UISHOT_INSTALL_DIR:-/Applications}"
DEST_APP="$DEST_DIR/$APP_NAME"
API_URL="${UISHOT_API_URL:-https://api.github.com/repos/$REPO/releases/latest}"
DOWNLOAD_BASE="${UISHOT_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download}"
SUMS_NAME="SHA256SUMS.txt"

die() {
  echo "Erro: $*" >&2
  exit 1
}

if [ "$(uname -s)" != "Darwin" ]; then
  die "este instalador suporta apenas macOS."
fi

ARCH="$(uname -m)"
if [ "$ARCH" != "arm64" ]; then
  die "apenas Apple Silicon (arm64) está empacotado atualmente (detectado: $ARCH)."
fi

for tool in curl shasum ditto; do
  command -v "$tool" >/dev/null 2>&1 || die "ferramenta necessária não encontrada: $tool"
done

TMP_DIR="$(mktemp -d)"
NEW_TMP=""
OLD_TMP=""
cleanup() {
  rm -rf "$TMP_DIR"
  [ -n "$NEW_TMP" ] && rm -rf "$NEW_TMP"
  return 0
}
trap cleanup EXIT

curl_fetch() {
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 \
    ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "$@"
}

resolve_latest_tag() {
  local json tag
  if ! json="$(curl_fetch "$API_URL")"; then
    die "não foi possível consultar a última versão em $API_URL.
  Verifique sua conexão (ou o limite de requisições do GitHub; defina GITHUB_TOKEN)
  ou informe a versão manualmente, por exemplo: install.sh v0.3.1"
  fi
  tag="$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  if [ -z "$tag" ]; then
    die "a resposta de $API_URL não contém 'tag_name'. Informe a versão manualmente, por exemplo: install.sh v0.3.1"
  fi
  printf '%s' "$tag"
}

if [ "$VERSION" = "latest" ]; then
  echo "▸ Consultando a última versão de ${REPO}…"
  TAG="$(resolve_latest_tag)"
else
  case "$VERSION" in
    v*) TAG="$VERSION" ;;
    *) TAG="v$VERSION" ;;
  esac
fi

if [[ ! "$TAG" =~ ^v[0-9A-Za-z._-]+$ ]]; then
  die "nome de versão inválido: $TAG"
fi

ASSET_NAME="uishot-${TAG}-macos-arm64.zip"
ZIP_PATH="$TMP_DIR/$ASSET_NAME"
SUMS_PATH="$TMP_DIR/$SUMS_NAME"

echo "▸ Baixando $ASSET_NAME ($TAG)…"
curl_fetch -o "$ZIP_PATH" "$DOWNLOAD_BASE/$TAG/$ASSET_NAME" \
  || die "falha ao baixar $DOWNLOAD_BASE/$TAG/$ASSET_NAME (a versão $TAG existe e tem pacote para arm64?)."
curl_fetch -o "$SUMS_PATH" "$DOWNLOAD_BASE/$TAG/$SUMS_NAME" \
  || die "falha ao baixar $SUMS_NAME da release $TAG; não é possível verificar a integridade."

echo "▸ Verificando SHA-256…"
EXPECTED="$(awk -v name="$ASSET_NAME" '
  { file = $2; sub(/^\*/, "", file) }
  file == name { print tolower($1); exit }
' "$SUMS_PATH")"
if [[ ! "$EXPECTED" =~ ^[0-9a-f]{64}$ ]]; then
  die "$ASSET_NAME não consta (ou tem hash inválido) em $SUMS_NAME; instalação cancelada."
fi
ACTUAL="$(shasum -a 256 "$ZIP_PATH" | awk '{ print tolower($1) }')"
if [ "$ACTUAL" != "$EXPECTED" ]; then
  die "SHA-256 não confere para $ASSET_NAME.
  esperado: $EXPECTED
  obtido:   $ACTUAL
  Nada foi instalado nem removido."
fi
echo "  ✓ $ACTUAL"

echo "▸ Extraindo pacote…"
STAGE_DIR="$TMP_DIR/stage"
mkdir -p "$STAGE_DIR"
ditto -xk "$ZIP_PATH" "$STAGE_DIR" || die "falha ao extrair $ASSET_NAME."
STAGED_APP="$STAGE_DIR/$APP_NAME"
if [ ! -d "$STAGED_APP" ] || [ ! -x "$STAGED_APP/Contents/MacOS/uishot" ]; then
  die "o pacote não contém um $APP_NAME válido."
fi

mkdir -p "$DEST_DIR" 2>/dev/null || true
if [ ! -w "$DEST_DIR" ]; then
  die "sem permissão de escrita em $DEST_DIR. Execute com um usuário administrador ou use sudo."
fi

# Copia para o mesmo diretório do destino para que a troca final seja um simples `mv`.
NEW_TMP="$DEST_DIR/.$APP_NAME.new.$$"
OLD_TMP="$DEST_DIR/.$APP_NAME.old.$$"
echo "▸ Instalando em ${DEST_APP}…"
rm -rf "$NEW_TMP" "$OLD_TMP"
ditto "$STAGED_APP" "$NEW_TMP" || die "falha ao copiar o app para $DEST_DIR. O app instalado não foi alterado."

# Remove somente a quarentena (build ainda sem Developer ID / notarização Apple).
xattr -dr com.apple.quarantine "$NEW_TMP" 2>/dev/null || true

if [ -e "$DEST_APP" ]; then
  mv "$DEST_APP" "$OLD_TMP" || die "não foi possível mover a versão instalada. Ela não foi alterada."
fi
if ! mv "$NEW_TMP" "$DEST_APP"; then
  if [ -e "$OLD_TMP" ]; then
    mv "$OLD_TMP" "$DEST_APP" || true
  fi
  die "falha ao colocar a nova versão em $DEST_APP; a versão anterior foi restaurada."
fi
NEW_TMP=""
rm -rf "$OLD_TMP"

echo "✓ uishot $TAG instalado em $DEST_APP"
echo "  Abra com: open \"$DEST_APP\""
