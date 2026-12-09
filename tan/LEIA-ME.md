# TAN! Suporte

Cliente de acesso remoto da TAN!, derivado do [RustDesk](https://github.com/rustdesk/rustdesk) 1.5.0.

## Branches e remotos

- `tan`: nossa variante (todo o trabalho vai aqui).
- `upstream`: remoto do RustDesk oficial, para puxar atualizações (`git fetch upstream --tags`).
- `libs/hbb_common` foi incorporado ao repositório (era submódulo) porque o nome e o servidor padrão moram nele.

## O que foi personalizado

| O quê | Onde |
|---|---|
| Nome interno `TANSuporte` (pasta de instalação, serviço, registro, `tansuporte://`) | `libs/hbb_common/src/config.rs` (`APP_NAME`, `ORG`) |
| Nome exibido "TAN! Suporte" (título da janela) | `flutter/lib/common.dart` (`getWindowName`), `flutter/windows/runner/main.cpp`, `src/core_main.rs` |
| Servidor e chave fixos no build | `config.rs` lê `RENDEZVOUS_SERVER` e `RS_PUB_KEY` em tempo de compilação |
| Cores (azul `#1E3A8A`, ID em laranja `#F26522`) | `flutter/lib/common.dart` (`MyTheme`) |
| Metadados do exe (ProductName, descrição, copyright) | `Cargo.toml`, `libs/portable/Cargo.toml`, `flutter/windows/runner/Runner.rc` |
| Ícones | gerados por `tan/gerar_icones.py` a partir de `tan/marca/` |

O nome interno não tem espaço nem "!" de propósito: ele vira esquema de URI, nome de serviço do Windows e nome do exe instalado.

## Trocar a logo

Substitua os dois arquivos e faça commit:

- `tan/marca/icone.png`: quadrado, 1024x1024, fundo transparente ou com o quadrado azul.
- `tan/marca/icone.svg`: a mesma arte em vetor (aparece na tela inicial do app).

Hoje: T! de headset (quadrado azul #1E3A8A, T e headset brancos, "!" e microfone em laranja #F26522), do sistema de ícones de produto da marca (`TANWeb\docs\marca-tan\02_ICONS`). `icone.png` tem cantos transparentes; `icone.svg` é vetorial, só paths. O balão de chat "T!" passou a ser o ícone da Central de Atendimento.

## Gerar o exe

O build roda no GitHub Actions (`.github/workflows/tan-windows.yml`), porque montar o ambiente local
(Rust 1.75, LLVM 15, vcpkg, Flutter 3.24.5 com engine do RustDesk) é pesado. Leva por volta de 1 hora na primeira vez.

1. Suba esta branch para um repositório no GitHub.
2. Em *Settings > Secrets and variables > Actions > Variables*, crie:
   - `RENDEZVOUS_SERVER` (ex.: `suporteremoto.tansistemas.com.br`)
   - `RS_PUB_KEY` (conteúdo de `id_ed25519.pub` do `hbbs`)
3. (Opcional para produção) Em *Secrets*, crie `WIN_CERT_PFX_B64` (certificado Code Signing `.pfx` em base64) e `WIN_CERT_PASSWORD`. Quando definidos, o workflow assina os `.exe` com `signtool` (SHA-256 + timestamp) antes de publicar.
4. Rode o workflow "TAN! Suporte - Windows" (aba Actions, *Run workflow*) ou crie uma tag `tan-v1.0.0`.
5. Baixe o artefato `tan-suporte-cliente-x64` / `tan-suporte-tecnico-x64` (já vem com o arquivo `.sha256`).

Com tag `tan-v*`, o exe e o `.sha256` também são publicados como Release.

## Servidor próprio

Sem `RENDEZVOUS_SERVER`, o cliente usa o servidor público do RustDesk (funciona, mas é compartilhado e às vezes lento).
Para servidor próprio, sobe-se o `rustdesk-server` (`hbbs` + `hbbr`, código aberto) numa VPS com portas TCP 21115-21117 e UDP 21116, iniciando com `-k _` para aceitar somente clientes com a sua `RS_PUB_KEY`.

## Licença (AGPL-3.0) e rotina de segurança

- O cliente derivado do RustDesk é **GNU AGPL-3.0**:
  - Mantenha este repositório público sempre atualizado com a tag exata de cada versão distribuída.
  - Mantenha o arquivo `LICENCE` e os avisos/links de licença e código-fonte nas telas **Sobre** (`tan_sobre.dart`) e **Cliente** (`tan_cliente_home.dart`).
- **Atualizações de segurança do `upstream`**: acompanhe os releases/advisories do RustDesk e aplique patches de segurança periodicamente (`git fetch upstream --tags` e `cherry-pick` das correções críticas) antes de gerar nova tag `tan-v*`.
