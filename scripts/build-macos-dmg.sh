#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/uishot.app"
ICON_PATH="$ROOT_DIR/apps/macos/Resources/AppIcon.icns"

DO_BUILD=false
if [ "${1:-}" = "--build" ]; then
  DO_BUILD=true
fi

if [ "$DO_BUILD" = true ] || [ ! -d "$APP_DIR" ]; then
  bash "$ROOT_DIR/scripts/build-macos-app.sh"
fi

if [ ! -d "$APP_DIR" ]; then
  echo "Erro: $APP_DIR não encontrado." >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_DIR/Contents/Info.plist")"
ARCH="$(uname -m)"
VOL_NAME="uishot"
DMG_FINAL="$DIST_DIR/uishot-v${VERSION}-macos-${ARCH}.dmg"
SHA_FINAL="${DMG_FINAL}.sha256"

TMP_DIR="$(mktemp -d)"
MOUNT_DIR=""
cleanup() {
  if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
    hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

BG_1X="$TMP_DIR/bg_1x.png"
BG_2X="$TMP_DIR/bg_2x.png"
BG_TIFF="$TMP_DIR/background.tiff"
STAGE_DIR="$TMP_DIR/stage"
DMG_RW="$TMP_DIR/uishot-rw.dmg"

echo "▸ Gerando arte de fundo Retina do instalador DMG…"
BG_GEN_SWIFT="$TMP_DIR/gen_bg.swift"
cat > "$BG_GEN_SWIFT" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let out1x = URL(fileURLWithPath: args[1])
let out2x = URL(fileURLWithPath: args[2])
let versionText = args[3]

let logicalW: CGFloat = 660
let logicalH: CGFloat = 420

// Coordenadas top-down idênticas ao Finder (position of item).
let leftIconTopCenter = CGPoint(x: 185, y: 218)
let rightIconTopCenter = CGPoint(x: 475, y: 218)
let slotSize = CGSize(width: 158, height: 158)

func render(scale: CGFloat, to url: URL) throws {
    let pixelW = Int(logicalW * scale)
    let pixelH = Int(logicalH * scale)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelW,
        height: pixelH,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Falha ao criar CGContext")
    }

    // Trabalha em coordenadas top-down (origem no topo esquerdo), iguais ao Finder.
    ctx.scaleBy(x: scale, y: scale)
    let graphics = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.current = graphics

    // Fundo escuro com gradiente sutil.
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(srgbRed: 0.063, green: 0.067, blue: 0.086, alpha: 1.0),
            CGColor(srgbRed: 0.098, green: 0.106, blue: 0.137, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 0, y: logicalH),
        end: CGPoint(x: logicalW, y: 0),
        options: []
    )

    // Brilho sutil da marca #FF6543 no topo central.
    let glowGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(srgbRed: 1.0, green: 0.396, blue: 0.263, alpha: 0.16),
            CGColor(srgbRed: 1.0, green: 0.396, blue: 0.263, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: logicalW / 2, y: logicalH - 40),
        startRadius: 10,
        endCenter: CGPoint(x: logicalW / 2, y: logicalH - 40),
        endRadius: 310,
        options: []
    )

    // Helper: converte retângulo top-down para CG bottom-up.
    func cgRect(topX x: CGFloat, topY y: CGFloat, width w: CGFloat, height h: CGFloat) -> CGRect {
        CGRect(x: x, y: logicalH - y - h, width: w, height: h)
    }

    // Slots translúcidos para os dois ícones.
    for center in [leftIconTopCenter, rightIconTopCenter] {
        let r = cgRect(
            topX: center.x - slotSize.width / 2,
            topY: center.y - slotSize.height / 2 + 12,
            width: slotSize.width,
            height: slotSize.height
        )
        let path = CGPath(roundedRect: r, cornerWidth: 26, cornerHeight: 26, transform: nil)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.045))
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.11))
        ctx.setLineWidth(1.0)
        ctx.addPath(path)
        ctx.strokePath()
    }

    // Seta #FF6543 central apontando para a direita (Apps).
    let arrowCenterY = logicalH - (leftIconTopCenter.y + 8)
    let arrowLeftX: CGFloat = 296
    let arrowRightX: CGFloat = 364
    let arrowColor = CGColor(srgbRed: 1.0, green: 0.396, blue: 0.263, alpha: 0.96)
    ctx.setStrokeColor(arrowColor)
    ctx.setLineWidth(3.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    ctx.move(to: CGPoint(x: arrowLeftX, y: arrowCenterY))
    ctx.addLine(to: CGPoint(x: arrowRightX, y: arrowCenterY))
    ctx.strokePath()

    ctx.move(to: CGPoint(x: arrowRightX - 13, y: arrowCenterY + 11))
    ctx.addLine(to: CGPoint(x: arrowRightX, y: arrowCenterY))
    ctx.addLine(to: CGPoint(x: arrowRightX - 13, y: arrowCenterY - 11))
    ctx.strokePath()

    // Desenha texto usando coordenadas NSGraphicsContext não invertidas para nitidez máxima.
    let textCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.current = textCtx

    let titleStr = NSAttributedString(
        string: "uishot",
        attributes: [
            .font: NSFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.96)
        ]
    )
    let titleSize = titleStr.size()
    titleStr.draw(at: NSPoint(x: (logicalW - titleSize.width) / 2, y: logicalH - 68))

    let subStr = NSAttributedString(
        string: "Arraste para a pasta Aplicativos para instalar",
        attributes: [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.62)
        ]
    )
    let subSize = subStr.size()
    subStr.draw(at: NSPoint(x: (logicalW - subSize.width) / 2, y: logicalH - 96))

    let footerStr = NSAttributedString(
        string: "v\(versionText) · macOS",
        attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.38)
        ]
    )
    let footerSize = footerStr.size()
    footerStr.draw(at: NSPoint(x: (logicalW - footerSize.width) / 2, y: 22))

    NSGraphicsContext.current = nil
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("Falha ao salvar PNG")
    }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) {
        fatalError("Falha ao finalizar PNG")
    }
}

try render(scale: 1.0, to: out1x)
try render(scale: 2.0, to: out2x)
SWIFT

swift "$BG_GEN_SWIFT" "$BG_1X" "$BG_2X" "$VERSION"
/usr/bin/tiffutil -cathidpicheck "$BG_1X" "$BG_2X" -out "$BG_TIFF" >/dev/null

echo "▸ Preparando conteúdo do volume…"
mkdir -p "$STAGE_DIR/.background"
/usr/bin/ditto "$APP_DIR" "$STAGE_DIR/uishot.app"
ln -s /Applications "$STAGE_DIR/Applications"
cp "$BG_TIFF" "$STAGE_DIR/.background/background.tiff"
if [ -f "$ICON_PATH" ]; then
  cp "$ICON_PATH" "$STAGE_DIR/.VolumeIcon.icns"
fi

APP_MB="$(du -sm "$STAGE_DIR" | awk '{print $1}')"
IMAGE_MB=$((APP_MB + 35))

echo "▸ Criando imagem gravável temporária (${IMAGE_MB}MB)…"
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDRW \
  -fs HFS+ \
  -size "${IMAGE_MB}m" \
  "$DMG_RW" >/dev/null

echo "▸ Montando volume para aplicar layout do Finder…"
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$DMG_RW")"
MOUNT_DIR="$(echo "$ATTACH_OUT" | awk '/\/Volumes\// {for (i=3;i<=NF;i++) printf "%s%s",$i,(i<NF?" ":""); print ""}' | tail -n 1)"

if [ -z "$MOUNT_DIR" ] || [ ! -d "$MOUNT_DIR" ]; then
  echo "Erro: falha ao montar $DMG_RW." >&2
  exit 1
fi

if [ -f "$MOUNT_DIR/.VolumeIcon.icns" ]; then
  /usr/bin/SetFile -a C "$MOUNT_DIR" || true
fi
/usr/bin/SetFile -a V "$MOUNT_DIR/.background" || true

echo "▸ Configurando visual da janela do instalador…"
if ! osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 140, 860, 560}
    set viewOptions to icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "uishot.app" of container window to {185, 218}
    set position of item "Applications" of container window to {475, 218}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
then
  echo "⚠ Aviso: macOS não permitiu estilizar o Finder via AppleScript; o DMG será gerado sem posicionamento automático."
fi

sync
sleep 1

echo "▸ Desmontando volume temporário…"
DETACHED=false
for attempt in 1 2 3 4 5; do
  if hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1; then
    DETACHED=true
    break
  fi
  sleep 1
done
if [ "$DETACHED" = false ]; then
  hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
fi
MOUNT_DIR=""

echo "▸ Compactando instalador final (UDZO zlib-9)…"
rm -f "$DMG_FINAL" "$SHA_FINAL"
hdiutil convert "$DMG_RW" -format UDZO -imagekey zlib-level=9 -o "$DMG_FINAL" >/dev/null

CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
if [ "$CODESIGN_IDENTITY" != "-" ]; then
  echo "▸ Assinando DMG ($CODESIGN_IDENTITY)…"
  codesign --force --sign "$CODESIGN_IDENTITY" --timestamp "$DMG_FINAL"
fi

echo "▸ Verificando integridade do DMG…"
hdiutil verify "$DMG_FINAL" >/dev/null
shasum -a 256 "$DMG_FINAL" > "$SHA_FINAL"

echo "✓ Instalador DMG gerado: $DMG_FINAL"
echo "✓ Checksum SHA-256: $SHA_FINAL"
du -sh "$DMG_FINAL"
