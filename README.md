# Print Studio

Estúdio nativo de prints HD construído com **core em Rust + motor CDP paralelo** e **UI nativa por SO** (macOS em **SwiftUI + AppKit**, com arquitetura pronta para Windows em **WinUI 3** via UniFFI).

Reescrita do zero do estúdio anterior (Electron + Next.js + Playwright), eliminando Node.js, servidor HTTP local, Electron, `sharp` e `JSZip`.

## Arquitetura

```text
print-studio/
├── Cargo.toml                 # Workspace Rust
├── crates/
│   ├── ps-core/               # Domínio puro: presets, janela/personalizado, jobs, URL gate, cookies, eventos
│   ├── ps-imaging/            # IHDR, streaming PNG (>512 MiB), thumbnails WebP SIMD, oxipng, ZIP streaming Stored
│   ├── ps-cdp/                # Motor Chromium/CDP paralelo + multi-SO/Edge + Chrome for Testing + LiveSession
│   ├── ps-ffi/                # Camada UniFFI (gera bindings Swift agora e C#/WinUI no futuro)
│   └── ps-cli/                # CLI standalone para automação, CI/CD e benchmarks
├── apps/
│   └── macos/                 # App nativo macOS (SwiftUI + AppKit + Quick Look + Drag & Drop)
└── scripts/
    ├── gen-swift-bindings.sh  # Gera bindings Swift a partir de ps-ffi
    └── build-macos-app.sh     # Compila e monta dist/Print Studio.app (macOS 14+)
```

### Destaques técnicos

- **Sem servidor local / sem porta fixa**: o app macOS linka `libps_ffi.a` diretamente em processo via UniFFI.
- **Descoberta multi-SO de navegadores**: localiza automaticamente **Google Chrome**, **Microsoft Edge**, **Brave**, **Arc**, **Vivaldi**, **Opera**, **Chromium** e cache do Playwright no macOS, Windows e Linux (priorizando Edge no Windows e com `CREATE_NO_WINDOW`).
- **Chrome for Testing sob demanda**: baixa e instala a versão `Stable` oficial com streaming e progresso em tempo real (`ps-cli install-browser` ou direto na UI), permitindo rodar mesmo sem Chromium instalado no sistema.
- **Motor CDP paralelo**: reutiliza um único processo Chromium com `BrowserContext` isolados (1×–6× workers) e cancelamento imediato via `CancellationToken`.
- **Preview ao vivo sem reload (`LiveSession`)**: streaming JPEG via `Page.startScreencast` + encaminhamento de mouse, scroll e teclado (`Input.*`). Funciona mesmo em sites que bloqueiam `<iframe>` (`X-Frame-Options` / CSP) e **restaura os estilos inline do DOM** após a captura.
- **Viewport por padrão + `Janela` + `Personalizado`**: captura exatamente o que aparece na tela por padrão (`--full-page` opt-in), acompanha o redimensionamento da janela sem faixa branca no fundo e aceita resoluções/proporções personalizadas com cálculo automático de escala (`1×` / `2×` / `3×` / fracionária).
- **Zero Base64 na UI**: as imagens e thumbnails WebP (geradas com `fast_image_resize` SIMD) são gravadas direto em disco e trafegam apenas caminhos de arquivo pela fronteira FFI.
- **Páginas gigantes (> 16.384 px / > 512 MiB)**: fallback automático de captura em *tiles* com *stitch* vertical streaming em Rust (`png`), sem estourar limite de memória nem o teto de 16.383 px do WebP nos thumbnails.
- **ZIP streaming `Stored`**: empacota PNG/WebP sem desperdiçar CPU recomprimindo com `DEFLATE`.
- **Script DOM canônico único**: `crates/ps-cdp/scripts/dom_prep.js` substitui a antiga duplicação entre Playwright e Electron.

## Pré-requisitos

- **Rust** (`rustup`, toolchain `stable`)
- **macOS 14+**: Swift 6 / Command Line Tools (não exige Xcode completo)
- **Navegador Chromium** (Google Chrome, Microsoft Edge, Brave, Arc, Vivaldi, Opera, Chromium) **ou** download integrado via `ps-cli install-browser` / botão **Baixar Chromium integrado…** na UI (também aceita `PRINT_STUDIO_CHROME=/caminho/para/bin`).

## Uso — CLI (`ps-cli`)

```bash
# Listar todos os navegadores Chromium detectados (* = padrão automático)
ps-cli doctor

# Baixar e instalar o Chrome for Testing gerenciado pelo Print Studio
ps-cli install-browser

# Listar presets disponíveis
ps-cli presets

# Capturar em lote paralelo (viewport por padrão) com ZIP
ps-cli capture https://exemplo.com \
  --presets desktop-app,mobile-app,tablet-app,ig-story \
  --themes dark,light \
  --scale 2 \
  --concurrency 4 \
  --out ./shots \
  --zip

# Capturar com página inteira vertical, resolução personalizada e Microsoft Edge
ps-cli capture https://exemplo.com \
  --full-page \
  --custom 1920x1080 \
  --browser "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
```

Opções principais: `--format png|webp`, `--optimize` (`oxipng` lossless), `--full-page`, `--custom LxA`, `--browser <PATH>`, `--open-selector "<css>"`, `--cookie "a=1; b=2"`, `--wait-ms 400`.

## Uso — App nativo macOS (`Print Studio.app`)

```bash
./scripts/build-macos-app.sh
open "dist/Print Studio.app"
```

Recursos nativos incluídos:
- **Barra de endereço estilo Safari** com feedback imediato de foco (anel de destaque, globo deslizando à esquerda, cursor piscando) e botão **Atualizar** à direita
- **Barra de menus macOS estruturada**: `Print Studio`, `Arquivo`, `Captura`, `Dispositivos`, `Preview` e `Visualizar`
- **Seletor de escala em largura total**, modo **Janela** responsivo (sem faixa branca), **Personalizado** com proporções (`Livre`, `16:9`, `4:3`, `1:1`, `4:5`, `9:16`) e auto-escala
- **Preview ao vivo via CDP** com captura **Paralelo** (herda cookies da sessão) ou **Ao vivo** (estado atual de UI/modais sem reload)
- **Galeria em overlay fullscreen**: scroll vertical sobre toda a janela, **clique simples expande o print inline** com respiro nas margens e navegação `←`/`→`, **duplo clique abre no Quick Look** nativo do macOS (e menu de contexto com **Abrir na Pré-Visualização**)
- **Persistência na sessão**: acumula capturas entre rodadas; ao fechar (`×`, `⌘W`, `⌘Q`), pergunta se deseja **Salvar em pasta…**, **Sair sem salvar** ou **Cancelar**
- **Opções Avançadas (`⌘,`)**: seletor de navegador (`Automático` + detectados), download do Chromium integrado com progresso, seletor modal, cookies, PNG/WebP, `oxipng`, concorrência CDP e pasta padrão
- **Drag & Drop nativo** direto para Figma, Slack, Notion ou Finder
- Atalhos: `⌘R` capturar, `⌘.` cancelar, `⌘G` galeria, `⌘S` salvar todas em pasta, `⌘⇧S` exportar ZIP, `⌘L` focar endereço, `⌘⇧R` recarregar preview, `⌘⇧F` alternar página inteira

## Testes

```bash
cargo test --workspace --exclude ps-imaging
cargo test -p ps-imaging --release
cargo clippy --workspace --all-targets
```

Os testes E2E em `crates/ps-cli/tests/e2e_capture.rs` sobem um servidor HTTP local e validam captura paralela real no Chromium, viewport padrão exato, resolução personalizada, abertura de modal via `openSelector`, geração de thumbnail WebP, criação de ZIP e cancelamento via `CancellationToken`.

## Métricas medidas (macOS arm64)

| Métrica | Electron + Next.js (anterior) | Rust + SwiftUI nativo (v0.1.0) |
|---|---|---|
| Bundle `Print Studio.app` | 872 MB (DMG 305 MB) | **~11 MB** (link estático `libps_ffi.a` com TLS + downloader) |
| Binário CLI `ps-cli` (release) | — | **~8 MB** (standalone com TLS + downloader) |
| Lote 18 prints 2× full-page (9 presets × 2 temas + thumbnails WebP + ZIP) | Sequencial | **5.93 s** (`rust-cdp 4×`) |

## Roadmap

- **Windows nativo (`apps/windows`)**: shell **WinUI 3** (`NavigationView`, `CommandBar`, **Mica**) consumindo a mesma biblioteca `ps-ffi` via `uniffi-bindgen-cs` (descoberta/spawn Edge + Windows já prontos no core).
- **Compositor de Mockups (`ps-imaging`)**: molduras de dispositivos, gradientes, sombras e padding via `tiny-skia`.
- **Cenários declarativos (`print-studio.toml`)**: fluxos multi-passo reproduzíveis em CI/CD.
- **Histórico & Cofre de Sessões**: SQLite local + Keychain/Credential Manager do SO.
- **Visual Diff**: comparação perceptual entre rodadas.
