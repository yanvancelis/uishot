# uishot

[![CI](https://github.com/yanvancelis/uishot/actions/workflows/ci.yml/badge.svg)](https://github.com/yanvancelis/uishot/actions/workflows/ci.yml)

**Faça capturas de interfaces de aplicações web em produção e em `localhost`, em lote, em vários endpoints e nos temas claro e escuro, pelo app nativo para macOS ou pela CLI.**

<!--
  Espaço reservado para o GIF ou screenshot principal (hero).
  Adicione o arquivo em docs/images/hero.gif (ou .png) e troque este comentário por:
  ![uishot capturando uma página em vários dispositivos e temas](docs/images/hero.gif)
-->

Digite um endereço online ou localhost, selecione os dispositivos (celular, tablet, desktop, formatos para redes sociais) e os temas, e o uishot entrega todas as capturas de uma só vez, em PNG ou WebP, prontas em um ZIP e organizadas dentro da interface. Tudo roda em paralelo sobre um Chromium real, com páginas inteiras, resolução personalizada e abertura de modais antes do print. A mesma engine está disponível na CLI (`uishot capture`), ideal para scripts e rotinas agênticas.

Como complemento, o app para macOS também grava fluxos de navegação em MP4 ou GIF, com edição, narração e webcam, permitindo também a captura telas e janelas do seu Mac.

## Por que existe

O uishot nasceu de uma necessidade real minha enquanto product designer: gerar capturas das interfaces de sites e de `localhost` para vários dispositivos e temas, com alta qualidade e sem precisar fazer print a print. Começou com o nome **Print Studio**, evoluindo posteriormente para esta ferramenta nativa. Foi desenvolvido com assistência de agentes de codificação, com a curadoria de produto, usabilidade e testes feitas por mim mesmo. Estou disponibilizando como uma pequena contribuição, principalmente para comunidades de Design de UI/UX e Produtos com código aberto sob a licença GPL.

## O que o uishot entrega

### Captura de prints e preview ao vivo
- **Vários dispositivos em um clique:** gere capturas de celular, tablet, desktop ou a visão atual, tudo em uma única rodada.
- **Tema claro e escuro juntos:** Quando houver temas claros e escuros, você pode realizar o print nas duas versões, sem trocar configurações manualmente.
- **Navegador integrado:** navegue no site dentro do próprio app, faça login, abra menus ou modais e capture exatamente o estado que está na tela, sem recarregar a página.
- **Detecção automática de projetos em `localhost`:** A tela inicial exibe servidores locais em execução para abertura rápida com um clique.
- **Só o que aparece ou a página inteira:** por padrão o uishot captura exatamente a área visível da tela, com opção de ativar a página inteira verticalmente quando precisar.
- **Resolução personalizada e escala automática:** defina largura e altura, escolha proporções prontas (`Livre`, `16:9`, `4:3`, `1:1`, `4:5`, `9:16`) e deixe o app ajustar a escala (`1x`, `2x` ou `3x`).
- **Captura de Menus em Lote (beta e opcional):** Acessível pelo menu `Captura`, mapeia rotas internas de sites e SPAs para capturar várias telas em sequência.

### Dois canais de captura e gravação de fluxos
- **Navegador integrado ou Tela e Janela do macOS:** alterne o canal de captura direto na barra superior. No modo desktop (`ScreenCaptureKit`, macOS 14+), um seletor visual lista todas as telas e janelas abertas com busca e filtros (`Todos`, `Telas`, `Janelas`).
- **HUD flutuante para tela cheia:** ao capturar uma tela inteira, uma barra flutuante discreta fica fora da gravação com controles rápidos de print, vídeo, áudio e encerramento.
- **Gravação de fluxos em MP4 e GIF animado:** grave sua navegação real com apontador personalizável (`Agente` com etiqueta, `Círculo`, `Normal` ou `Oculto`), cores primárias extraídas automaticamente da página (ou cor HEX manual) e efeito de onda no clique.
- **Webcam (PiP) com remoção de fundo:** ative a câmera direto na barra lateral com preview, escolha posição, formato e tamanho na ilha de edição e use o recorte de fundo local via Apple Vision.
- **Narração em áudio e transcrição local:** selecione o microfone antes de gravar e, na ilha de edição, transcreva a narração localmente com Apple Speech para gerar legendas editáveis, exportar `.SRT`, copiar texto para TTS ou gerar roteiro para agentes de IA.

### Ilha de edição em três abas (`Editar`, `Visualizar`, `Exportar`)
- **Editar:** painel lateral organizado por categorias (`Mouse`, `Webcam`, `Áudio` e `Saída`), edição direta na view por trecho (recorte/crop, zoom com ponto de foco e legenda posicionada) e timeline multi-faixa real (`V1 Tela`, `V2 Cam`, `A1 Áudio`) com divisão de trechos, remoção e restauração não destrutiva, marcadores de entrada e saída, velocidade (`0.5x` a `2x`), loop, print de frame, desfazer/refazer, zoom e rolagem horizontal mantendo os cabeçalhos das faixas fixos.
- **Visualizar:** lista em vidro translúcido reunindo a **Versão principal** editada, os **Trechos da timeline** criados e os **Recortes salvos** (MP4/GIF) da sessão, com players nativos em loop, cópia rápida, compartilhamento nativo do macOS (AirDrop, Mensagens, etc.) e abertura no Finder.
- **Exportar:** preview ao vivo com escolha de **Origem** (versão principal ou trecho específico), perfis focados em uso (`Página web`, `Chat e redes`, `Normal`, `YouTube`, `Máxima`), escolha de codec (`H.264` ou `HEVC`), `Fast Start para Web`, ajuste fino de resolução e FPS, pacote `.ZIP` completo (vídeo, prints, áudio e legenda) e botão **Exportação rápida** na barra superior para salvar ou exportar em MP4/GIF sem trocar de aba.

### Biblioteca de Sessões, instalação e atualizações
- **Biblioteca unificada de Sessões:** prints, vídeos, GIFs e áudios ficam salvos automaticamente na pasta escolhida por você, organizados por sessão. Renomear sessões e arquivos na interface atualiza diretamente os arquivos no Finder.
- **Hover rápido e visualização em tela cheia:** passe o mouse para visualizar ou copiar rapidamente entre chats e documentos, clique para ampliar com cabeçalho contextual e dê duplo clique para abrir no Quick Look nativo do macOS.
- **Arrastar e soltar:** puxe imagens direto da galeria para o Figma, Slack, Notion ou Finder.
- **Miniatura flutuante pós-captura:** ao tirar um print de tela pela barra flutuante de captura, uma miniatura aparece no canto da tela (sem roubar o foco) para arrastar direto para outros apps, copiar, abrir no Quick Look/galeria ou mostrar no Finder. Configurável em `Opções Avançadas`.
- **Instalador nativo `.dmg` e atualização em um clique:** instale arrastando para `Aplicativos` (o app também sugere mover/substituir automaticamente se aberto a partir do `.dmg` ou de `Downloads`). Quando sair uma nova versão, um botão aparece na barra superior para baixar, verificar a integridade, instalar e reiniciar.
- **Sem pedir acesso a outros apps no modo navegador:** na primeira abertura, o uishot baixa silenciosamente o próprio motor de captura em segundo plano, apenas uma vez. A permissão de Gravação de Tela do macOS só é solicitada quando você usa o canal de Tela e Janela.

## Como instalar no macOS (Apple Silicon, macOS 14+)

### Instalador `.dmg` (recomendado)

1. Baixe `uishot-vX.Y.Z-macos-arm64.dmg` na página de [Releases](https://github.com/yanvancelis/uishot/releases).
2. Abra o `.dmg` e arraste **uishot** para a pasta **Aplicativos** (substituindo caso já exista uma versão anterior).
3. Como esta versão ainda não possui certificado Developer ID da Apple, na primeira abertura o macOS pode exibir um aviso dizendo que não conseguiu verificar o app. Basta clicar em **OK**, abrir **Ajustes do Sistema, Privacidade e Segurança**, rolar até **Segurança** e clicar em **Abrir Mesmo Assim**.

### Instalação rápida pelo terminal

Este método coloca o `uishot.app` direto em `Aplicativos`, sem o aviso de quarentena do Safari:

```bash
curl -fsSL https://raw.githubusercontent.com/yanvancelis/uishot/main/scripts/install.sh | bash
```

O script consulta a última release no GitHub, baixa o `.zip` e confere o SHA-256 contra o `SHA256SUMS.txt` da própria release antes de instalar. Só substitui o app existente depois que o novo foi baixado, verificado e extraído; se qualquer etapa falhar (inclusive a consulta à API do GitHub), ele para com uma mensagem de erro e não altera nada. Para instalar uma versão específica: `bash install.sh v0.3.1`.

### Download manual em `.zip`

1. Baixe `uishot-vX.Y.Z-macos-arm64.zip` na página de Releases e descompacte.
2. Mova o `uishot.app` para a pasta **Aplicativos**.
3. Opcionalmente, confira o SHA-256 do `.zip` com o `SHA256SUMS.txt` da release (`shasum -a 256 uishot-vX.Y.Z-macos-arm64.zip`).
4. Se preferir liberar a quarentena pelo terminal antes de abrir, remova apenas o atributo de quarentena do Gatekeeper:

```bash
xattr -dr com.apple.quarantine /Applications/uishot.app
open /Applications/uishot.app
```

> **Dica sobre Gravação de Tela no macOS:** ao atualizar uma versão assinada localmente (*ad-hoc*), se o macOS continuar pedindo permissão mesmo com o toggle ativado, remova o `uishot` em **Ajustes do Sistema, Privacidade e Segurança, Gravação de Tela** com `(−)`, adicione o `/Applications/uishot.app` novamente com `(+)` e clique em **Reiniciar uishot**.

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
| Abrir ou fechar sessões | `⌘G` |
| Salvar todas em uma pasta | `⌘S` |
| Exportar todas como ZIP | `⌘⇧S` |
| Opções avançadas | `⌘,` |
| Quick Look da última captura | `⌘Y` |

## Atalhos da ilha de edição

| Ação | Atalho |
|---|---|
| Reproduzir ou pausar | `Espaço` |
| Dividir trecho no playhead | `B` ou `⌘B` |
| Remover ou restaurar trecho selecionado | `⌫` |
| Marcar entrada / saída | `I` / `O` |
| Adicionar marcador | `M` |
| Capturar print do frame atual | `P` |
| Ativar ou desativar loop | `L` |
| Alternar faixas (Mouse / Webcam / Áudio) | `C` / `V` / `A` |
| Zoom da timeline (`1x` a `4x`) | `+` / `-` / `0` |
| Desfazer / Refazer | `⌘Z` / `⇧⌘Z` |
| Ver lista de atalhos | `?` |
| Fechar ilha de edição | `Esc` |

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

- **Versão nativa para Windows:** mesma experiência rápida e integrada ao visual do Windows 11, aproveitando o Microsoft Edge já instalado e transcrição local compatível.
- **Molduras e mockups prontos:** adicione dispositivos, fundos com gradiente, sombras e espaçamento direto antes de exportar.
- **Roteiros automáticos (`uishot.toml`):** salve fluxos de captura reutilizáveis para atualizar imagens de produto sempre que lançar uma novidade.
- **Histórico e comparação visual:** acompanhe mudanças entre versões da mesma tela lado a lado.

---

## Para desenvolvedores: arquitetura e detalhes técnicos

O core é escrito em Rust, integrado por UniFFI à interface nativa de cada sistema operacional (atualmente SwiftUI + AppKit + AVFoundation + Vision + Speech + ScreenCaptureKit no macOS, com base pronta para WinUI 3 no Windows).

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
│   └── macos/                 # App nativo macOS (SwiftUI + AppKit + ilha NLE + ScreenCaptureKit + Vision + Speech)
└── scripts/
    ├── gen-swift-bindings.sh  # Gera bindings Swift a partir de uishot-ffi
    ├── build-macos-app.sh     # Compila, assina e monta dist/uishot.app (macOS 14+)
    ├── build-macos-dmg.sh     # Gera e verifica o instalador nativo Retina dist/uishot-vX.Y.Z-macos-arm64.dmg
    └── install.sh             # Instala a release em /Applications sem quarentena
```

### Destaques técnicos

- **Sem servidor local ou porta fixa:** o app macOS linka `libuishot_ffi.a` estaticamente em processo via UniFFI.
- **Descoberta multi-SO de navegadores:** localiza Google Chrome, Microsoft Edge, Brave, Arc, Vivaldi, Opera, Chromium e cache do Playwright no macOS, Windows e Linux (com `CREATE_NO_WINDOW` no Windows e leitura de versão via `Contents/Info.plist` no macOS sem executar apps de terceiros). Também aceita `UISHOT_CHROME` (com fallback para `PRINT_STUDIO_CHROME`).
- **Chrome for Testing gerenciado:** consulta o canal `Stable` oficial, faz download em streaming com progresso, extrai preservando permissões e symlinks e limpa versões antigas automaticamente.
- **Motor CDP paralelo:** reutiliza um único processo Chromium com `BrowserContext` isolados (`1x` a `6x` workers) e cancelamento imediato via `CancellationToken`.
- **Preview ao vivo (`LiveSession`):** streaming JPEG em resolução Retina 2x via `Page.startScreencast` com encaminhamento de mouse, scroll e teclado (`Input.*`), funcionando mesmo em sites com `X-Frame-Options` ou CSP restritiva, e restaurando os estilos inline do DOM após cada captura.
- **Canal Desktop (`ScreenCaptureKit`):** descoberta e stream nativos de telas e janelas no macOS 14+ com HUD não ativável (`sharingType = .none`) excluído da captura e rastreamento de cursor/cliques a 30 Hz sem exigir Acessibilidade.
- **Composição de vídeo e áudio nativa:** exportação MP4 (`H.264` e `HEVC` com `shouldOptimizeForNetworkUse`), GIF animado, muxing com `AVMutableCompositionTrack.scaleTimeRange` para cortes e velocidade, remoção de fundo da webcam via Apple Vision e transcrição local via Apple Speech.
- **Assinatura persistente local:** `scripts/build-macos-app.sh` detecta automaticamente um certificado autoassinado chamado `uishot Local Dev` (ou `Developer ID Application` / `Apple Development`) no Keychain, preservando permissões TCC do macOS entre recompilações locais.
- **Zero Base64 na UI e páginas gigantes:** imagens e thumbnails WebP (`fast_image_resize` SIMD) são gravados direto em disco, com *stitch* streaming linha a linha para páginas acima de 16.384 px / 512 MiB e ZIP streaming `Stored`.

### Build e testes locais

Pré-requisitos: `rustup` (o CI usa a versão fixada em `.github/workflows/ci.yml`) e, no macOS 14+, Swift 6 / Command Line Tools (não exige Xcode completo).

```bash
# Compilar e gerar o app macOS assinado (detecta uishot Local Dev, Developer ID ou ad-hoc)
./scripts/build-macos-app.sh
open "dist/uishot.app"

# Gerar o instalador DMG nativo com arte Retina e verificação hdiutil
./scripts/build-macos-dmg.sh

# Executar testes e análise estática
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace --exclude uishot-imaging
cargo test -p uishot-imaging --release

# Testes do app macOS (XCTest; precisa dos bindings gerados por scripts/gen-swift-bindings.sh)
swift test --package-path apps/macos

# Teste do instalador (release falsa em disco, sem rede) e lint dos scripts
bash scripts/test-install.sh
shellcheck -x scripts/*.sh
```

Veja [CONTRIBUTING.md](CONTRIBUTING.md) para o fluxo completo de contribuição. Os testes ponta a ponta em `crates/uishot-cli/tests/e2e_capture.rs` iniciam um servidor HTTP local e validam captura paralela real, viewport padrão exato, resolução personalizada, abertura de modal via `openSelector`, geração de thumbnail WebP, criação de ZIP e cancelamento via `CancellationToken`.

### Métricas medidas (macOS arm64)

| Métrica | Electron + Next.js (anterior) | Rust + SwiftUI nativo (v0.3.0) |
|---|---|---|
| Bundle `uishot.app` | 872 MB (DMG 305 MB) | **26 MB** (com ilha NLE, `ScreenCaptureKit`, Vision, Speech e `libuishot_ffi.a`) |
| Instalador `.dmg` (arm64) | 305 MB | **~7 MB** (UDZO comprimido com arte Retina) |
| Lote 18 prints 2x full-page (9 presets x 2 temas, thumbnails WebP e ZIP) | sequencial | **5.93 s** (`rust-cdp 4x`) |

## Privacidade

O uishot é *local-first* e **não tem telemetria**: não há contas, analytics nem envio de dados de uso. Capturas, gravações, áudio, webcam, transcrições e sessões ficam no seu Mac, na pasta de biblioteca que você escolher.

A transcrição de narração usa o Apple Speech **somente no dispositivo**. Se o idioma escolhido não estiver disponível para reconhecimento local, o uishot recusa a transcrição e mostra um aviso (em vez de enviar o áudio para servidores da Apple).

O uishot **não é um app 100% offline**. Estes são os acessos de rede que ele faz:

| Quando | Para quê | Destino |
|---|---|---|
| Primeira abertura do app (ou `uishot install-browser`) | Baixar uma vez o Chrome for Testing, o motor de captura integrado | `googlechromelabs.github.io` (metadados) e o endereço de download informado por esses metadados, do Google |
| Periodicamente (a cada 6 horas) e ao clicar em "Verificar agora" | Verificar novas versões; ao atualizar, baixar o pacote e o `SHA256SUMS.txt` | API e releases do GitHub (`api.github.com`, `github.com`). Pode ser desativado em Opções avançadas, "Verificar atualizações automaticamente" |
| A cada captura ou preview | Carregar os sites que você mandou capturar, incluindo os recursos que essas páginas pedem (e, no mapeamento de rotas, outras páginas do mesmo site) | O site informado, visto pelo Chromium como em qualquer navegador |
| Detecção de servidores locais | Procurar servidores de desenvolvimento | Somente `127.0.0.1` (sua própria máquina) |
| Instalação pelo terminal (`install.sh`) | Baixar a release e o `SHA256SUMS.txt` | API e releases do GitHub |

As permissões do macOS (Gravação de Tela, Câmera, Microfone, Reconhecimento de Fala) só são pedidas quando você usa o recurso correspondente.

## Licença

Este projeto é distribuído sob a licença **GNU General Public License v3.0 ou posterior (GPL-3.0-or-later)**. Veja o arquivo [LICENSE](LICENSE) para o texto completo.

O uishot é fornecido **"no estado em que se encontra" (AS IS), sem garantia de qualquer tipo**. Em espírito, conforme as seções 15 e 16 da GPL: não há garantia além da exigida por lei, e, na extensão máxima permitida, os autores e detentores dos direitos não respondem por danos decorrentes do uso ou da impossibilidade de uso do programa. O texto vinculante é o do [LICENSE](LICENSE) (em inglês).

## Contribuindo e segurança

Contribuições são bem-vindas: veja [CONTRIBUTING.md](CONTRIBUTING.md). Para reportar vulnerabilidades de forma responsável, veja [SECURITY.md](SECURITY.md).
