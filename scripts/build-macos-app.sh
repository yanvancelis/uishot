#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.cargo/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

bash "$ROOT_DIR/scripts/gen-swift-bindings.sh"

echo "▸ Compilando uishot (SwiftPM release)…"
swift build --package-path "$ROOT_DIR/apps/macos" -c release

APP_DIR="$ROOT_DIR/dist/uishot.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

cp "$ROOT_DIR/apps/macos/.build/release/uishot" "$MACOS/uishot"
chmod +x "$MACOS/uishot"

if [ -f "$ROOT_DIR/apps/macos/Resources/AppIcon.icns" ]; then
  cp "$ROOT_DIR/apps/macos/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"
fi

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>pt-BR</string>
  <key>CFBundleDisplayName</key>
  <string>uishot</string>
  <key>CFBundleExecutable</key>
  <string>uishot</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.yanvancelis.uishot</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>uishot</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.3.2</string>
  <key>CFBundleVersion</key>
  <string>12</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright © 2026 Yan Vancelis. Licença GNU GPL v3.0.</string>
  <key>NSCameraUsageDescription</key>
  <string>O uishot precisa da câmera para exibir sua webcam durante a gravação de fluxos.</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>O uishot precisa do microfone para gravar sua narração durante a captura de fluxos.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>O uishot usa o reconhecimento de fala local do macOS para transcrever sua narração em legendas e roteiro.</string>
  <key>NSScreenCaptureUsageDescription</key>
  <string>O uishot precisa de acesso à gravação de tela para capturar janelas, telas e áudio do sistema do seu Mac em alta qualidade.</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

if [ -z "${CODESIGN_IDENTITY:-}" ]; then
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  if grep -q '"uishot Local Dev"' <<<"$IDENTITIES"; then
    CODESIGN_IDENTITY="uishot Local Dev"
  else
    DEV_ID="$(echo "$IDENTITIES" | sed -n 's/.*"\(Developer ID Application[^"]*\)".*/\1/p' | head -n 1 || true)"
    APPLE_DEV="$(echo "$IDENTITIES" | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -n 1 || true)"
    if [ -n "$DEV_ID" ]; then
      CODESIGN_IDENTITY="$DEV_ID"
    elif [ -n "$APPLE_DEV" ]; then
      CODESIGN_IDENTITY="$APPLE_DEV"
    else
      CODESIGN_IDENTITY="-"
    fi
  fi
fi

echo "▸ Assinando bundle ($CODESIGN_IDENTITY)…"
if [ "$CODESIGN_IDENTITY" = "-" ]; then
  codesign --force --deep --sign - "$APP_DIR"
elif [[ "$CODESIGN_IDENTITY" == "Developer ID"* ]]; then
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR"
else
  codesign --force --deep --sign "$CODESIGN_IDENTITY" "$APP_DIR"
fi
codesign --verify --deep --strict "$APP_DIR"
echo "✓ Assinatura verificada ($CODESIGN_IDENTITY)"

echo "✓ Bundle gerado: $APP_DIR"
du -sh "$APP_DIR"
