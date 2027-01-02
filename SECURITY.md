# Política de segurança

## Versões suportadas

Só a **versão mais recente** publicada em [Releases](https://github.com/yanvancelis/uishot/releases) recebe correções de segurança. O uishot atualmente suporta macOS 14+ em Apple Silicon.

## Como reportar uma vulnerabilidade

**Não abra uma *issue* pública.** Use um destes canais:

1. Relato privado pelo GitHub: na aba [Security](https://github.com/yanvancelis/uishot/security) do repositório, clique em **Report a vulnerability**.
2. Se esse botão não estiver disponível, envie um e-mail para **yanvancelis@gmail.com** com o assunto `[uishot] vulnerabilidade`.

Inclua, se possível: versão do uishot e do macOS, passos para reproduzir, impacto esperado e, se tiver, uma prova de conceito. Evite enviar dados pessoais reais.

## O que esperar

- Confirmação de recebimento em até 7 dias.
- Avaliação e, se confirmada, correção na próxima release, com crédito a quem reportou (se desejado).
- Pedimos divulgação coordenada: aguarde a correção ser publicada antes de divulgar detalhes.

Este é um projeto mantido por uma pessoa, sem garantia de prazo (veja a seção de licença no [README](README.md)); faremos o possível para responder rápido.

## Escopo e pontos de atenção

Áreas onde um relato é especialmente útil:

- Instalação e atualização (`scripts/install.sh`, atualizador do app, verificação de SHA-256).
- Download do Chrome for Testing e execução do Chromium controlado via CDP.
- Tratamento de URLs e cookies informados para captura (por exemplo, acesso indevido a serviços locais ou redes internas).
- Manipulação de arquivos na biblioteca de sessões e exportações.

Fora de escopo: problemas que exijam acesso físico ao Mac já desbloqueado, ou o aviso do Gatekeeper por o app ainda não ser assinado com Developer ID/notarizado (é conhecido e documentado no README).
