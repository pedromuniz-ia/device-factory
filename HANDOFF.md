# HANDOFF — Projeto device-factory

(verbatim handoff, pasted 2026-12-17)

## 0. Contexto mínimo (leia em 60s)

Objetivo: "VMOS caseiro" — instanciar N Androids completos e isolados localmente, cada um apresentando perfil de Galaxy S22, com saída de rede própria (proxy), interface visível (scrcpy) e reset barato.

Uso: operar múltiplas identidades em farm local, sem device físico e sem pagar cloud. Custo-alvo: ~zero, exceto proxy.

Base técnica: redroid (Android em container Docker sobre Linux). Fidelidade alta, densidade alta, custo baixo.

## 1. Decisões fechadas — não reabrir

| Decisão | Valor |
|---|---|
| Runtime | redroid em Docker |
| Arquitetura | arm64 com tradução libndk (TikTok é arm64) |
| Android | 13 (SDK 33) — cobre o que TikTok/IG exigem hoje |
| GMS | obrigatório (imagem com GApps pico arm64) |
| Perfil | Galaxy S22 (SM-S901B), 1080×2340 |
| Rede | um container de saída por instância (gluetun/WireGuard ou SOCKS5 dedicado) |
| Proxy | estático por identidade; rotativo só na criação de conta nova |
| Estado | um volume nomeado por instância; reset = restaurar volume de template |
| Controle | scrcpy (visual) + ADB TCP (automação) |
| Automação | uiautomator2 ou Appium sobre ADB |
| Limite físico | Play Integrity / Key Attestation checa chave assinada por hardware — não é simulável por container. Aceito. |

## 2. Repo skeleton

```
device-factory/
├── HANDOFF.md
├── README.md
├── devices/
│   └── s22.yaml
├── net/
│   └── gluetun.env.example
├── compose/
│   └── docker-compose.base.yml
├── scripts/
│   ├── device
│   └── lib.sh
└── docs/
    └── decisions.log.md
```

## 3. Perfil do device — devices/s22.yaml

```yaml
name: s22
model: SM-S901B
brand: samsung
manufacturer: samsung
device: r0q
product: r0qxxx
fingerprint: samsung/r0qxxx/r0q:13/TP1A.220624.014/S901BXXU2CVH9:user/release-keys
release: "13"
sdk: "33"
resolution: 1080x2340
dpi: 420
locale: pt-BR
timezone: America/Sao_Paulo
```

Também distinto por instância (evita correlação): Android ID, ro.serialno, MAC da interface virtual, hostname, clipboard off.

## 4. Fase 1 — PoC (1 instância, meta: 1 dia)

Critério de aceite, em ordem:

- módulo binder_linux carregado no host (`lsmod | grep binder`)
- redroid arm64+libndk+Android 13 sobe
- GMS ok, Play Services atualizado
- TikTok instala e abre
- scrcpy espelha e recebe input
- volume sobrevive a restart; reset volta ao limpo

## 5. Fase 2 — Multi-instância (meta: 2–3 dias)

- wrapper `./device new|start|stop|screen|reset|destroy <nome>`
- 1 container de saída por instância, DNS dentro do túnel
- perfil S22 aplicado via props de boot
- template de volume limpo (clone-on-new)
- script de aquecimento (scroll/follow/like) com jitter de ritmo

Dimensionamento: ~2 GB RAM/instância + ~1 GB host. 32 GB ≈ 6–8 instâncias. Disco ~4–6 GB/instância, SSD obrigatório. Render por software funciona, mas GPU via Mesa é o caminho para conforto.

## 6. Riscos / pontos de atenção

- GMS é o item que morde — resolve antes de escalar instâncias.
- Tag de imagem muda entre versões — confirmar libndk no repo, não confiar de memória.
- DNS leak correlaciona contas — DNS obrigatoriamente pelo túnel.
- Volume compartilhado = identidades vazando — volume é 1:1 com instância, sempre.
- Rotativo na sessão = alarme — IP que muda no meio do uso é sinal estranho pro app.

## 7. Contrato de trabalho com os modelos executores

Cada prompt é autocontido, entrega um artefato, e não decide arquitetura.

| Papel | Quem | Por quê |
|---|---|---|
| Mente / decisão / arquitetura | DeepSeek | orquestra, escreve prompts, revisa, decide |
| Implementação de código | Codex | escreve o bash/Python/Dockerfile |
| Deep research de versões e tags | Gemini | descobre tag redroid, GApps, requisitos de kernel |
| Revisão / documentação | Claude | revisa scripts, escreve README, aponta furos |

## 8. Prompts

### TASK A — Codex · wrapper scripts/device
Escreva um CLI em bash chamado device para gerenciar instâncias Android em containers Docker (imagem redroid). Comandos: `new <nome> [--profile s22] [--proxy URL]`, `start <nome>`, `stop <nome>`, `screen <nome>` (`scrcpy -s <ip:porta>`), `reset <nome>` (destrói o volume da instância e recria a partir de um volume template limpo), `destroy <nome>`, `list`.
Requisitos: um volume Docker nomeado por instância (`df-<nome>-data`); uma rede Docker própria por instância; porta ADB/janela distinta por instância; estado em arquivo `state/<nome>.env` (profile, proxy, portas). Se `--proxy` for passado, anexar a instância à rede de saída correspondente.
Entrega: `scripts/device` e `scripts/lib.sh`, com `set -euo pipefail`, e exemplo de uso no cabeçalho. Não use dependências além de docker e coreutils.

### TASK B — Gemini · research de tags e GApps
Pesquise e responda, com fontes: (1) qual tag de imagem redroid docker atualmente suporta Android 13 arm64 com tradução libndk; (2) o método atual recomendado para incluir Google Play Services (GApps pico arm64) na imagem redroid, e a tag/caminho do pacote; (3) requisitos exatos do kernel do host para binder_linux (versão mínima, módulos, comandos de verificação) em Ubuntu; (4) parâmetros de boot do redroid para resolução, DPI e props customizadas (ro.product.model, ro.build.fingerprint, etc.), com o nome exato das variáveis de ambiente. Formato: lista objetiva, uma linha por achado, com link.

### TASK C — Codex · compose base
Escreva `compose/docker-compose.base.yml` para uma instância redroid genérica: variáveis de perfil via env_file, volume `df-${INSTANCE}-data` em `/data`, ADB exposto em porta parametrizada, `privileged: true`, e montagem de `/dev/binderfs` (ou dispositivo binder conforme o kernel). Inclua um serviço gluetun (imagem `qmcgaw/gluetun`) com WireGuard via env, em rede própria, e comentário mostrando como a instância usa essa rede. Entregue também `net/gluetun.env.example`.

### TASK D — Claude · revisão
Revise `scripts/device`, `scripts/lib.sh` e `compose/docker-compose.base.yml` quanto a: vazamento de estado entre instâncias, erro de quoting/`set -e`, portas colidindo, e falha de DNS dentro do túnel. Entregue lista de issues numerada, com sugestão de patch por issue.
