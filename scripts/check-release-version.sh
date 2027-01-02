#!/usr/bin/env bash
#
# Confere se a versão está alinhada em todos os arquivos do projeto.
# Com um argumento (tag vX.Y.Z ou X.Y.Z), também exige que a tag coincida.
#
# Uso:
#   scripts/check-release-version.sh
#   scripts/check-release-version.sh v0.3.1
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TAG="${1:-}"

die() {
  echo "Erro: $*" >&2
  exit 1
}

workspace_version() {
  awk '
    $0 == "[workspace.package]" { in_ws = 1; next }
    in_ws && /^\[/ { in_ws = 0 }
    in_ws && $1 == "version" {
      gsub(/"/, "", $3)
      print $3
      exit
    }
  ' "$ROOT_DIR/Cargo.toml"
}

plist_short_version() {
  awk '
    /CFBundleShortVersionString/ {
      getline
      gsub(/.*<string>|<\/string>.*/, "")
      print
      exit
    }
  ' "$ROOT_DIR/scripts/build-macos-app.sh"
}

lock_version() {
  local crate="$1"
  awk -v name="$crate" '
    $0 == "name = \"" name "\"" {
      getline
      gsub(/"/, "", $3)
      print $3
      exit
    }
  ' "$ROOT_DIR/Cargo.lock"
}

VERSION="$(workspace_version)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "versão inválida em Cargo.toml: ${VERSION:-<vazia>}"

PLIST_VERSION="$(plist_short_version)"
if [ "$PLIST_VERSION" != "$VERSION" ]; then
  die "CFBundleShortVersionString em scripts/build-macos-app.sh ($PLIST_VERSION) difere de Cargo.toml ($VERSION)."
fi

for crate in uishot-core uishot-imaging uishot-cdp uishot-ffi uishot-cli; do
  crate_version="$(lock_version "$crate")"
  if [ "$crate_version" != "$VERSION" ]; then
    die "Cargo.lock: $crate está em ${crate_version:-<ausente>}, esperado $VERSION."
  fi
done

if [ -n "$TAG" ]; then
  case "$TAG" in
    v*) TAG_VERSION="${TAG#v}" ;;
    *) TAG_VERSION="$TAG"; TAG="v$TAG" ;;
  esac
  [[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "tag inválida: $TAG (esperado vX.Y.Z)."
  if [ "$TAG_VERSION" != "$VERSION" ]; then
    die "a tag $TAG não coincide com a versão do projeto ($VERSION)."
  fi
  echo "✓ Tag $TAG coincide com a versão $VERSION"
else
  echo "✓ Versão $VERSION alinhada em Cargo.toml, Cargo.lock e scripts/build-macos-app.sh"
fi
