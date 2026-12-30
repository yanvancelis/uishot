# Print Studio

Estúdio nativo de prints HD construído com **core em Rust + motor CDP paralelo** e **UI nativa por SO** (macOS em **SwiftUI + AppKit**, com arquitetura pronta para Windows em **WinUI 3** via UniFFI).

Reescrita do zero do estúdio anterior (Electron + Next.js + Playwright), eliminando Node.js, servidor HTTP local, Electron, `sharp` e `JSZip`.

## Arquitetura

```text
print-studio/
├── Cargo.toml                 # Workspace Rust
├── crates/
│   ├── ps-core/               # Domínio puro: presets, jobs, URL gate, cookies, eventos
│   ├── ps-imaging/            # IHDR, thumbnails WebP SIMD, oxipng, ZIP streaming Stored, stitch vertical
│   ├── ps-cdp/                # Motor Chromium/CDP paralelo + Live Screencast/Input + dom_prep.js único
│   ├── ps-ffi/                # Camada UniFFI (gera bindings Swift agora e C#/WinUI no futuro)
│   └── ps-cli/                # CLI standalone para automação, CI/CD e benchmarks
├── apps/
│   └── macos/                 # App nativo macOS (SwiftUI + AppKit + Quick Look + Drag & Drop)
└── scripts/
    ├── gen-swift-bindings.sh  # Gera bindings Swift a partir de ps-ffi
    └── build-macos-app.sh     # Compila e monta dist/Print Studio.app
```

### Destaques técnicos

- **Sem servidor local / sem porta fixa**: o app macOS linka `libps_ffi.a` diretamente em processo via UniFFI.
- **Motor CDP paralelo**: reutiliza um único processo Chromium com `BrowserContext` isolados (1×–6× workers) e cancelamento imediato via `CancellationToken`.
- **Preview ao vivo sem reload (`LiveSession`)**: streaming JPEG via `Page.startScreencast` + encaminhamento de mouse, scroll e teclado (`Input.*`). Funciona mesmo em sites que bloqueiam `<iframe>` (`X-Frame-Options` / CSP) e **restaura os estilos inline do DOM** após a captura.
- **Zero Base64 na UI**: as imagens e thumbnails WebP (geradas com `fast_image_resize` SIMD) são gravadas direto em disco e trafegam apenas caminhos de arquivo pela fronteira FFI.
- **ZIP streaming `Stored`**: empacota PNG/WebP sem desperdiçar CPU recomprimindo com `DEFLATE`.
- **Páginas gigantes (> 16.384 px)**: fallback automático de captura em *tiles* com *stitch* vertical em Rust.
- **Script DOM canônico único**: `crates/ps-cdp/scripts/dom_prep.js` substitui a antiga duplicação entre Playwright e Electron.

## Pré-requisitos

- **Rust** (`rustup`, toolchain `stable`)
- **macOS**: Swift 6 / Command Line Tools (não exige Xcode completo)
- **Navegador Chromium** instalado no sistema (Google Chrome, Brave, Microsoft Edge ou Chromium) — ou defina `PRINT_STUDIO_CHROME=/caminho/para/chrome`.

## Uso — CLI (`ps-cli`)

```bash
# Verificar navegador detectado
cargo run --release -p ps-cli -- doctor

# Listar presets disponíveis
cargo run --release -p ps-cli -- presets

# Capturar em lote paralelo com ZIP
cargo run --release -p ps-cli -- capture https://exemplo.com \
  --presets desktop-app,mobile-app,web-hero,ig-story \
  --themes dark,light \
  --scale 2 \
  --concurrency 4 \
  --out ./shots \
  --zip
```

Opções principais: `--format png|webp`, `--optimize` (`oxipng` lossless), `--viewport-only`, `--open-selector "<css>"`, `--cookie "a=1; b=2"`, `--wait-ms 400`.

## Uso — App nativo macOS (`Print Studio.app`)

```bash
./scripts/build-macos-app.sh
open "dist/Print Studio.app"
```

Recursos nativos incluídos:
- `NavigationSplitView` com barra lateral de presets e `Avançado` (seletor modal, cookies, PNG/WebP, `oxipng`, concorrência CDP)
- Preview ao vivo via CDP (Desktop, Mobile, Mobile+) com captura **Paralelo** (herda cookies da sessão) ou **Ao vivo** (estado atual de UI/modais sem reload)
- **Quick Look** (clique em qualquer print ou pressione Espaço)
- **Drag & Drop nativo** direto para Figma, Slack, Notion ou Finder
- Atalhos: `⌘R` capturar, `⌘.` cancelar, `⌘S` exportar ZIP, `⌘L` focar endereço, `⌘⇧R` recarregar preview

## Testes

```bash
cargo test --workspace
cargo clippy --workspace --all-targets
```

Os testes E2E em `crates/ps-cli/tests/e2e_capture.rs` sobem um servidor HTTP local e validam captura paralela real no Chromium, dimensões em pixels, abertura de modal via `openSelector`, geração de thumbnail WebP, criação de ZIP e cancelamento via `CancellationToken`.

## Métricas medidas (macOS arm64)

| Métrica | Electron + Next.js (anterior) | Rust + SwiftUI nativo (novo) |
|---|---|---|
| Bundle `Print Studio.app` | 872 MB (DMG 305 MB) | **6.5 MB** (link estático `libps_ffi.a`) |
| Binário CLI `ps-cli` (release) | — | **3.4 MB** |
| Lote 18 prints 2× full-page (9 presets × 2 temas + thumbnails WebP + ZIP) | Sequencial | **5.93 s** (`rust-cdp 4×`) |

## Roadmap

- **Windows nativo (`apps/windows`)**: shell **WinUI 3** (`NavigationView`, `CommandBar`, **Mica**) consumindo a mesma biblioteca `ps-ffi` via `uniffi-bindgen-cs`.
- **Compositor de Mockups (`ps-imaging`)**: molduras de dispositivos, gradientes, sombras e padding via `tiny-skia`.
- **Cenários declarativos (`print-studio.toml`)**: fluxos multi-passo reproduzíveis em CI/CD.
- **Histórico & Cofre de Sessões**: SQLite local + Keychain/Credential Manager do SO.
- **Visual Diff**: comparação perceptual entre rodadas.
