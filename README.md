# uishot

**Capture telas de qualquer site ou aplicativo em alta definição, em vários dispositivos e temas de uma só vez.**

O uishot é um app leve para macOS (e CLI) feito para quem precisa apresentar, revisar ou documentar interfaces sem perder tempo tirando print por print. Digite o endereço, escolha os tamanhos de tela, e receba todas as imagens organizadas em segundos, prontas para portfólios, apresentações, redes sociais, documentação ou revisões de design.

## O que o uishot entrega

- **Vários dispositivos em um clique:** gere capturas de celular, tablet, desktop, janela atual e formatos sociais ao mesmo tempo, tudo em uma única rodada.
- **Tema claro e escuro juntos:** veja e salve as duas versões da mesma página sem precisar trocar configurações manualmente.
- **Preview ao vivo e interativo:** navegue no site dentro do próprio app, faça login, abra menus ou modais e capture exatamente o estado que está na tela, sem recarregar a página.
- **Só o que aparece ou a página inteira:** por padrão o uishot captura exatamente a área visível da tela, com opção de ativar a página inteira verticalmente quando você precisar.
- **Resolução personalizada e escala automática:** defina a largura e altura desejadas, escolha proporções prontas (`Livre`, `16:9`, `4:3`, `1:1`, `4:5`, `9:16`) e deixe o app ajustar a escala (`1x`, `2x` ou `3x`) automaticamente.
- **Galeria em tela cheia:** clique uma vez em qualquer captura para ampliar com respiro nas margens, navegue com as setas do teclado e dê duplo clique para abrir na visualização nativa do macOS (Quick Look).
- **Arrastar e soltar direto onde você trabalha:** puxe as imagens da galeria direto para o Figma, Slack, Notion ou Finder.
- **Sessão segura:** todas as capturas da mesma sessão ficam guardadas enquanto você navega por outras páginas. Ao fechar o app, ele pergunta se você quer salvar em uma pasta ou sair sem salvar.
- **Sem pedir acesso a outros apps:** na primeira abertura, o uishot baixa silenciosamente o próprio motor de captura em segundo plano, apenas uma vez, para funcionar sem incomodar você com pedidos de permissão do macOS.
- **Atualização automática em um clique:** quando sair uma nova versão, um botão aparece direto na barra superior para baixar, verificar a integridade, instalar e reiniciar o app já atualizado.
- **Captura de Menus em Lote (opcional):** acessível pelo menu `Captura`, mapeia automaticamente as rotas internas de sites e aplicativos SPA para você selecionar e capturar várias telas em sequência.

## Como instalar no macOS (Apple Silicon, macOS 14+)

### Instalação rápida pelo terminal (recomendada)

Este método coloca o `uishot.app` direto em `Aplicativos`, sem o aviso de quarentena do Safari:

```bash
# A partir deste repositório local (funciona em repositório privado com gh autenticado)
./scripts/install.sh

# Quando o repositório estiver público, basta rodar:
curl -fsSL https://raw.githubusercontent.com/yanvancelis/uishot/main/scripts/install.sh | bash
```

### Download manual pelas Releases

1. Baixe o arquivo `uishot-vX.Y.Z-macos-arm64.zip` na página de Releases e descompacte.
2. Mova o `uishot.app` para a pasta **Aplicativos**.
3. Como esta versão ainda não possui certificado Developer ID da Apple, na primeira abertura o macOS pode exibir um aviso dizendo que não conseguiu verificar o app. Basta clicar em **OK**, abrir **Ajustes do Sistema, Privacidade e Segurança**, rolar até **Segurança** e clicar em **Abrir Mesmo Assim**.

Se preferir liberar direto pelo terminal antes de abrir:

```bash
xattr -cr ~/Downloads/uishot.app
open ~/Downloads/uishot.app
```

## Atalhos úteis

| Ação | Atalho |
|---|---|
| Focar barra de endereço | `⌘L` |
| Colar endereço e abrir | `⌘⇧V` |
| Recarregar preview ao vivo | `⌘⇧R` |
| Capturar agora | `⌘R` |
| Cancelar captura | `⌘.` |
| Alternar página inteira | `⌘⇧F` |
| Captura de menus em lote | `⌘⇧M` |
| Abrir ou fechar galeria | `⌘G` |
| Salvar todas em uma pasta | `⌘S` |
| Exportar todas como ZIP | `⌘⇧S` |
| Opções avançadas | `⌘,` |
| Quick Look da última captura | `⌘Y` |

## Uso pelo terminal (CLI)

Se você gosta de automatizar capturas em scripts ou rotinas de design e engenharia, o uishot também traz uma ferramenta de linha de comando:

```bash
# Ver navegadores disponíveis no computador
uishot doctor

# Baixar o motor de captura integrado
uishot install-browser

# Ver todos os tamanhos prontos
uishot presets

# Mapear rotas internas de um site ou aplicativo SPA
uishot map https://exemplo.com --depth 2 --max-routes 20

# Capturar uma página em vários tamanhos e temas, já gerando um ZIP
uishot capture https://exemplo.com \
  --presets desktop-app,mobile-app,tablet-app,ig-story \
  --themes dark,light \
  --scale 2 \
  --concurrency 4 \
  --out ./shots \
  --zip

# Capturar página inteira em resolução personalizada usando o Microsoft Edge
uishot capture https://exemplo.com \
  --full-page \
  --custom 1920x1080 \
  --browser "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
```

Outras opções disponíveis: `--format png|webp`, `--optimize` (compressão PNG sem perdas), `--open-selector "<css>"` (clica em um botão para abrir modal ou menu antes do print), `--cookie "a=1; b=2"` e `--wait-ms 400`.

## O que vem por aí

- **Versão nativa para Windows:** mesma experiência rápida e integrada ao visual do Windows 11, aproveitando o Microsoft Edge já instalado.
- **Molduras e mockups prontos:** adicione dispositivos, fundos com gradiente, sombras e espaçamento direto antes de exportar.
- **Roteiros automáticos (`uishot.toml`):** salve fluxos de captura reutilizáveis para atualizar imagens de produto sempre que lançar uma novidade.
- **Histórico e comparação visual:** acompanhe mudanças entre versões da mesma tela lado a lado.

---

## Para desenvolvedores: arquitetura e detalhes técnicos

O projeto foi reescrito do zero para substituir a versão antiga em Electron, Next.js e Playwright, eliminando Node.js, servidor HTTP local, `sharp` e `JSZip`. O core é escrito em Rust, integrado por UniFFI à interface nativa de cada sistema operacional (atualmente SwiftUI + AppKit no macOS, com base pronta para WinUI 3 no Windows).

### Estrutura do repositório

```text
uishot/
├── Cargo.toml                 # Workspace Rust
├── crates/
│   ├── uishot-core/           # Domínio puro: presets, janela/personalizado, jobs, URL gate, cookies e eventos
│   ├── uishot-imaging/        # IHDR, streaming PNG (>512 MiB), thumbnails WebP SIMD, oxipng e ZIP Stored
│   ├── uishot-cdp/            # Motor Chromium/CDP paralelo, descoberta multi-SO, Edge, downloader e LiveSession
│   ├── uishot-ffi/            # Camada UniFFI (bindings Swift agora, C#/WinUI no futuro)
│   └── uishot-cli/            # CLI standalone (uishot)
├── apps/
│   └── macos/                 # App nativo macOS (SwiftUI + AppKit + Quick Look + Drag & Drop)
└── scripts/
    ├── gen-swift-bindings.sh  # Gera bindings Swift a partir de uishot-ffi
    ├── build-macos-app.sh     # Compila, assina e monta dist/uishot.app (macOS 14+)
    └── install.sh             # Instala a release em /Applications sem quarentena
```

### Destaques técnicos

- **Sem servidor local ou porta fixa:** o app macOS linka `libuishot_ffi.a` estaticamente em processo via UniFFI.
- **Descoberta multi-SO de navegadores:** localiza Google Chrome, Microsoft Edge, Brave, Arc, Vivaldi, Opera, Chromium e cache do Playwright no macOS, Windows e Linux (com `CREATE_NO_WINDOW` no Windows e leitura de versão via `Contents/Info.plist` no macOS sem executar apps de terceiros). Também aceita `UISHOT_CHROME` (com fallback para `PRINT_STUDIO_CHROME`).
- **Chrome for Testing gerenciado:** consulta o canal `Stable` oficial, faz download em streaming com progresso, extrai preservando permissões e symlinks e limpa versões antigas automaticamente.
- **Motor CDP paralelo:** reutiliza um único processo Chromium com `BrowserContext` isolados (`1x` a `6x` workers) e cancelamento imediato via `CancellationToken`.
- **Preview ao vivo (`LiveSession`):** streaming JPEG via `Page.startScreencast` com encaminhamento de mouse, scroll e teclado (`Input.*`), funcionando mesmo em sites com `X-Frame-Options` ou CSP restritiva, e restaurando os estilos inline do DOM após cada captura.
- **Zero Base64 na UI:** imagens e thumbnails WebP (`fast_image_resize` SIMD) são gravados direto em disco, trafegando apenas caminhos pela fronteira FFI.
- **Páginas gigantes (> 16.384 px / > 512 MiB):** captura em *tiles* com *stitch* vertical streaming linha a linha via crate `png` e recorte do topo para respeitar o limite de 16.383 px do formato WebP nos thumbnails.
- **ZIP streaming `Stored`:** empacota PNG e WebP sem desperdiçar CPU recomprimindo com `DEFLATE`.
- **Script DOM único:** `crates/uishot-cdp/scripts/dom_prep.js`.

### Build e testes locais

Pré-requisitos: `rustup` (toolchain `stable`) e, no macOS 14+, Swift 6 / Command Line Tools (não exige Xcode completo).

```bash
# Compilar e gerar o app macOS assinado (ad-hoc, ou com CODESIGN_IDENTITY para Developer ID)
./scripts/build-macos-app.sh
open "dist/uishot.app"

# Executar testes e análise estática
cargo test --workspace --exclude uishot-imaging
cargo test -p uishot-imaging --release
cargo clippy --workspace --all-targets
```

Os testes ponta a ponta em `crates/uishot-cli/tests/e2e_capture.rs` iniciam um servidor HTTP local e validam captura paralela real, viewport padrão exato, resolução personalizada, abertura de modal via `openSelector`, geração de thumbnail WebP, criação de ZIP e cancelamento via `CancellationToken`.

### Métricas medidas (macOS arm64)

| Métrica | Electron + Next.js (anterior) | Rust + SwiftUI nativo (v0.2.2) |
|---|---|---|
| Bundle `uishot.app` | 872 MB (DMG 305 MB) | **12 MB** (link estático `libuishot_ffi.a` com TLS e downloader) |
| Binário CLI `uishot` (release) | não havia | **7.9 MB** (standalone com TLS e downloader) |
| Lote 18 prints 2x full-page (9 presets x 2 temas, thumbnails WebP e ZIP) | sequencial | **5.93 s** (`rust-cdp 4x`) |

## Licença

Este projeto é distribuído sob a licença **GNU General Public License v3.0 (GPL-3.0-or-later)**. Veja o arquivo [LICENSE](LICENSE) para o texto completo.
