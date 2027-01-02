# Contribuindo com o uishot

Obrigado por querer ajudar! O uishot é um projeto aberto (GPL-3.0-or-later) e toda contribuição bem testada é bem-vinda: correções, testes, documentação, ideias e relatos de bugs.

## Antes de começar

- Para mudanças grandes ou que alterem o comportamento do produto, abra uma *issue* antes para alinhar a direção.
- Foco atual: macOS 14+ em Apple Silicon. Portes para Windows e Linux estão fora de escopo por enquanto.
- Ao participar, seja respeitoso e objetivo nas discussões.

## Como compilar

Pré-requisitos: macOS 14+ em Apple Silicon, [`rustup`](https://rustup.rs) e o Xcode (ou Command Line Tools) com Swift 6. O app usa APIs do macOS 26 atrás de `#available`, então compile com o SDK do Xcode 26. O CI usa a versão do Rust fixada em `.github/workflows/ci.yml`.

```bash
# Workspace Rust (core, imaging, cdp, ffi e CLI)
cargo build --workspace

# Gera os bindings Swift (UniFFI) e monta dist/uishot.app
./scripts/build-macos-app.sh
open dist/uishot.app

# CLI
cargo run -p uishot-cli -- doctor
```

## Como rodar os testes

Rode tudo o que o CI roda antes de abrir o PR:

```bash
# Rust
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace --exclude uishot-imaging
cargo test -p uishot-imaging --release

# App macOS (XCTest). Os bindings precisam existir: rode antes scripts/gen-swift-bindings.sh
bash scripts/gen-swift-bindings.sh
swift test --package-path apps/macos

# Scripts
bash scripts/test-install.sh
shellcheck -x scripts/*.sh
```

Observações:

- Os testes em `crates/uishot-cli/tests/e2e_capture.rs` e parte de `uishot-cdp` usam um Chromium real. Tenha Google Chrome, Edge ou Brave instalado, ou aponte `UISHOT_CHROME` para o executável. Sem navegador, os testes E2E são ignorados com uma mensagem.
- Os testes Swift não abrem janelas nem dependem de display: cobrem lógica de gravação, exportação, persistência e atualização.
- Mudou comportamento? Adicione ou ajuste testes. Corrigiu um bug? Inclua um teste que falharia sem a correção.

## Como publicar uma release

O fluxo é: atualizar a versão e integrar em `main`. O workflow [`.github/workflows/release.yml`](.github/workflows/release.yml) gera o app, o DMG, o ZIP, a CLI e o `SHA256SUMS.txt` e publica a release no GitHub.

1. Atualize a versão em `Cargo.toml` (`[workspace.package]`), em `Cargo.lock` (crates `uishot-*`) e em `scripts/build-macos-app.sh` (`CFBundleShortVersionString`). Incremente também `CFBundleVersion`. Confira com `bash scripts/check-release-version.sh`.
2. Abra o PR, espere o CI passar e faça o merge em `main`.
3. No merge em `main`, o workflow lê a versão do projeto. Se ainda não existir a tag `vX.Y.Z`, ele publica a release automaticamente e cria a tag no commit do merge. Se a tag já existir, nada é publicado.

A tag precisa ser `vX.Y.Z` e coincidir com a versão dos arquivos; senão o workflow falha e nada é publicado. O envio manual da tag (`git tag vX.Y.Z && git push origin vX.Y.Z`) continua funcionando. Também dá para disparar o mesmo workflow em **Actions → Release → Run workflow**, informando uma tag que já exista no remoto.

Em PRs que alteram o empacotamento, o mesmo workflow roda em modo dry-run: gera os artefatos e os envia como artifacts da Action, sem criar release.

A assinatura padrão no CI é *ad-hoc*, igual às releases feitas até aqui (sem Developer ID e sem notarização). Se no futuro houver certificado, cadastre os secrets `MACOS_CERT_P12` (arquivo `.p12` em Base64) e `MACOS_CERT_PASSWORD`; sem eles, o fallback continua *ad-hoc*.

Não publique a release à mão com `gh release create` enquanto o workflow estiver ativo, para não duplicar a tag.

## Expectativas para Pull Requests

- Um PR por assunto, pequeno e revisável, com descrição clara do **porquê**, do **o quê** e de **como foi testado**.
- O CI precisa passar (rustfmt, Clippy sem avisos, testes Rust e Swift, build do app, shellcheck).
- Não inclua assinatura, notarização, credenciais ou artefatos de build (`dist/`, `target/`, `.build/`).
- Atualize o `README.md` quando mudar algo visível para o usuário (instalação, CLI, privacidade).
- Mensagens de commit objetivas, de preferência no estilo `tipo(escopo): resumo` (por exemplo, `fix(cdp): ...`).
- Ao enviar código, você concorda que ele será distribuído sob a mesma licença do projeto (GPL-3.0-or-later).

## Contribuições assistidas por IA

Contribuições feitas com ajuda de IA são bem-vindas, assim como o próprio projeto foi construído com esse apoio. As regras são as mesmas de qualquer outra contribuição:

- Você é responsável pelo que envia: leia, entenda e revise cada linha antes de abrir o PR.
- Rode os testes localmente e diga no PR como validou a mudança. Não envie código gerado sem ter sido executado.
- Evite mudanças amplas, refatorações não pedidas e comentários que apenas narram o código.
- Não inclua código, texto ou assets cuja licença seja incompatível com a GPL-3.0-or-later.

## Segurança

Não abra *issues* públicas para vulnerabilidades. Siga o [SECURITY.md](SECURITY.md).
