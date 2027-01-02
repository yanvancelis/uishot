#!/usr/bin/env bash
#
# Testes do scripts/install.sh sem rede: monta uma "release" falsa em disco e
# aponta o instalador para ela via file://. Roda em macOS (usa ditto/shasum).
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL="$ROOT_DIR/scripts/install.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

TAG="v9.9.9"
ASSET="uishot-${TAG}-macos-arm64.zip"
REL="$WORK/releases/download/$TAG"
FAILURES=0
CASES=0

export UISHOT_DOWNLOAD_BASE="file://$WORK/releases/download"
export UISHOT_API_URL="file://$WORK/latest.json"

fail() {
  echo "  ✗ $*"
  FAILURES=$((FAILURES + 1))
}

make_release() {
  # $1 = marcador de conteúdo do app
  rm -rf "$WORK/build" "$WORK/releases"
  mkdir -p "$WORK/build/uishot.app/Contents/MacOS" "$REL"
  printf '#!/bin/sh\necho %s\n' "$1" >"$WORK/build/uishot.app/Contents/MacOS/uishot"
  chmod +x "$WORK/build/uishot.app/Contents/MacOS/uishot"
  printf '%s' "$1" >"$WORK/build/uishot.app/Contents/marker.txt"
  (cd "$WORK/build" && zip -qry "$REL/$ASSET" uishot.app)
  write_sums
  printf '{ "tag_name": "%s" }\n' "$TAG" >"$WORK/latest.json"
}

write_sums() {
  (cd "$REL" && shasum -a 256 "$ASSET" >SHA256SUMS.txt)
}

install_with_old_app() {
  DEST="$WORK/dest-$CASES"
  mkdir -p "$DEST/uishot.app/Contents"
  printf 'antigo' >"$DEST/uishot.app/Contents/marker.txt"
  export UISHOT_INSTALL_DIR="$DEST"
  OUT="$WORK/out-$CASES.txt"
  bash "$INSTALL" >"$OUT" 2>&1
  STATUS=$?
}

marker() {
  cat "$DEST/uishot.app/Contents/marker.txt" 2>/dev/null
}

leftovers() {
  find "$DEST" -maxdepth 1 -name '.uishot.app.*' | head -n 1
}

expect_kept_old_app() {
  [ "$(marker)" = "antigo" ] || fail "o app anterior foi alterado (marcador: $(marker))"
  [ -z "$(leftovers)" ] || fail "sobraram arquivos temporários em $DEST"
}

begin() {
  CASES=$((CASES + 1))
  echo "▸ $1"
}

begin "instala a última versão e substitui o app existente"
make_release "novo"
install_with_old_app
[ "$STATUS" -eq 0 ] || fail "status $STATUS: $(cat "$OUT")"
[ "$(marker)" = "novo" ] || fail "app não foi atualizado"
[ -x "$DEST/uishot.app/Contents/MacOS/uishot" ] || fail "binário sem permissão de execução"
[ -z "$(leftovers)" ] || fail "sobraram arquivos temporários"

begin "instala em diretório vazio com versão explícita (sem consultar a API)"
make_release "novo"
DEST="$WORK/dest-fresh"
mkdir -p "$DEST"
UISHOT_INSTALL_DIR="$DEST" UISHOT_API_URL="file://$WORK/nao-existe.json" bash "$INSTALL" 9.9.9 >"$WORK/out-fresh.txt" 2>&1
STATUS=$?
[ "$STATUS" -eq 0 ] || fail "status $STATUS: $(cat "$WORK/out-fresh.txt")"
[ "$(marker)" = "novo" ] || fail "app não foi instalado"

begin "falha da API 'latest' aborta sem cair em versão antiga"
make_release "novo"
UISHOT_API_URL="file://$WORK/nao-existe.json" install_with_old_app
[ "$STATUS" -ne 0 ] || fail "deveria falhar"
grep -q "não foi possível consultar a última versão" "$OUT" || fail "mensagem de erro ausente: $(cat "$OUT")"
expect_kept_old_app

begin "resposta da API sem tag_name aborta"
make_release "novo"
echo '{ "message": "Not Found" }' >"$WORK/latest.json"
install_with_old_app
[ "$STATUS" -ne 0 ] || fail "deveria falhar"
grep -q "tag_name" "$OUT" || fail "mensagem de erro ausente: $(cat "$OUT")"
expect_kept_old_app

begin "checksum divergente não instala nem remove o app atual"
make_release "novo"
printf '%s  %s\n' "$(printf '0%.0s' $(seq 1 64))" "$ASSET" >"$REL/SHA256SUMS.txt"
install_with_old_app
[ "$STATUS" -ne 0 ] || fail "deveria falhar"
grep -q "SHA-256 não confere" "$OUT" || fail "mensagem de erro ausente: $(cat "$OUT")"
expect_kept_old_app

begin "asset ausente no SHA256SUMS.txt aborta"
make_release "novo"
printf '%s  outro-arquivo.zip\n' "$(printf 'a%.0s' $(seq 1 64))" >"$REL/SHA256SUMS.txt"
install_with_old_app
[ "$STATUS" -ne 0 ] || fail "deveria falhar"
grep -q "não consta" "$OUT" || fail "mensagem de erro ausente: $(cat "$OUT")"
expect_kept_old_app

begin "SHA256SUMS.txt inexistente aborta"
make_release "novo"
rm -f "$REL/SHA256SUMS.txt"
install_with_old_app
[ "$STATUS" -ne 0 ] || fail "deveria falhar"
grep -q "verificar a integridade" "$OUT" || fail "mensagem de erro ausente: $(cat "$OUT")"
expect_kept_old_app

begin "pacote corrompido (hash correto, zip inválido) mantém o app atual"
make_release "novo"
printf 'isto nao e um zip' >"$REL/$ASSET"
write_sums
install_with_old_app
[ "$STATUS" -ne 0 ] || fail "deveria falhar"
expect_kept_old_app

begin "zip sem uishot.app mantém o app atual"
make_release "novo"
rm -f "$REL/$ASSET"
mkdir -p "$WORK/outro" && printf 'x' >"$WORK/outro/arquivo.txt"
(cd "$WORK/outro" && zip -qr "$REL/$ASSET" arquivo.txt)
write_sums
install_with_old_app
[ "$STATUS" -ne 0 ] || fail "deveria falhar"
grep -q "não contém" "$OUT" || fail "mensagem de erro ausente: $(cat "$OUT")"
expect_kept_old_app

echo
if [ "$FAILURES" -ne 0 ]; then
  echo "✗ $FAILURES falha(s) em $CASES casos"
  exit 1
fi
echo "✓ $CASES casos OK"
