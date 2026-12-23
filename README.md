# claude-setup

Um jeito de trabalhar com o Claude Code, empacotado para instalar em qualquer projeto, local ou na nuvem (claude.ai/code).

- A sessão principal vira **orquestrador**: quebra o trabalho em tarefas, escolhe o modelo certo para cada uma, escreve o brief, revisa o diff e faz o commit. Ela não escreve código do projeto.
- O trabalho vai para **workers**: Claude (Haiku, Sonnet, Opus) e OpenAI pelo Codex CLI.
- Regras **anti-overengineering** para todos.
- **Memória entre sessões** no git (`MEMORY.md` e `docs/STATUS.md`), para continuar de outra conta, outro PC ou outro container.
- Skills e plugins prontos, com os plugins de terceiros fixados por commit.

## O que instala no projeto

| Arquivo | O que é |
|---|---|
| `CLAUDE.md` | Bloco de regras no topo, entre `<!-- claude-setup:start -->` e `<!-- claude-setup:end -->`. O que já existia fica embaixo. |
| `AGENTS.md` | Regras do worker e o resumo padrão de 4 itens (mesmo esquema de marcadores). |
| `.claude/agents/` | `worker-haiku`, `worker-sonnet`, `worker-opus`. |
| `.claude/skills/` | claude-setup, unslop, apple-design, search-first, xtool, motion-principles. Ficam no repositório, então valem também nas sessões na nuvem. |
| `.claude/settings.json` | `availableModels` sem Fable, auto compact em 400k (Opus e Sonnet), marketplaces fixados por SHA e plugins habilitados. Mesclado: chaves existentes ficam. |
| `MEMORY.md` | Memória da conversa: pedidos, decisões, preferências e porquês. |
| `docs/STATUS.md` | Onde paramos: pronto, em andamento, próximo passo, pendências. |
| `docs/DELEGATION_LOG.md` | Uma linha por tarefa: data, tarefa, nível, modelo, resultado. |
| `.gitignore` | `.orchestrator/` (briefs e resultados do Codex) e `.env` (segredos). |

E na máquina: Codex CLI, yt-dlp e ffmpeg (para assistir vídeos), e os plugins abaixo.

## Modelos e roteamento

| Nível | Exemplos | Claude | Codex |
|---|---|---|---|
| 1. Mecânico | Formatar, renomear, docs, rodar testes e resumir | `worker-haiku` | `gpt-6-luna` |
| 2. Escopo claro | Uma rota da API, uma tela, uma função com testes | `worker-sonnet` | `gpt-6-luna` ou `gpt-6.2-sol` |
| 3. Difícil | Autenticação, upload, multiplataforma, bug sem causa clara, arquitetura | `worker-opus` | `gpt-6.2-sol` |
| 4. Crítico | Revisão de segurança antes de ir para a internet, mudança de arquitetura | `worker-opus` + segunda opinião | `gpt-6.3-astra` |

- Começa pelo nível mais baixo que resolve com segurança.
- Quem escreve não revisa: código de risco de uma família (Claude ou OpenAI) é revisado pela outra.
- Segurança e autenticação sempre passam pelo `worker-opus`.
- Fable e o alias `best` são proibidos (trava em `availableModels`).
- Os modelos OpenAI disponíveis dependem do plano da conta; o Passo 0 testa cada um.

As regras completas estão em [`templates/CLAUDE-block.md`](templates/CLAUDE-block.md).

## Como instalar

**Na nuvem (claude.ai/code), cole isto numa sessão nova** (a instalação roda na raiz do repositório aberto):

> Instala o claude-setup de https://github.com/Batatonez/claude-setup na raiz deste repo, faz commit e push, e me diz o que eu preciso fazer depois.

Escolha um jeito. Todos são idempotentes: rodar de novo atualiza o bloco de regras e completa o que faltar, sem duplicar nem apagar.

**Na nuvem, use (b).** A sessão na nuvem roda num container novo: plugin instalado com `/plugin` ou `claude plugin install` some na sessão seguinte, e marketplaces declarados no `.claude/settings.json` do repositório não são adicionados. O que passa de uma sessão para outra é (1) o que está commitado no repositório (`.claude/skills/`, agentes, settings) e (2) os marketplaces e plugins adicionados na sua conta em [claude.ai/customize/plugins](https://claude.ai/customize/plugins). Por isso, depois do commit, as 6 skills (inclusive `/claude-setup`) aparecem em toda sessão nova do repositório; os 7 plugins só aparecem se você adicionar os marketplaces na conta (veja "Plugins").

**Skills e plugins só aparecem numa sessão nova.** A lista é carregada no início da sessão; a sessão que instalou não os mostra. Feche e abra outra no mesmo repositório e branch. Isso é normal. O bloco do CLAUDE.md tem precedência sobre instruções antigas que contradigam o fluxo de trabalho, e a skill lista essas linhas conflitantes para você decidir se remove.

**(a) Como plugin, no terminal ou no app desktop** (Claude Code no seu computador):

```
/plugin marketplace add Batatonez/claude-setup
/plugin install orchestrator-kit@claude-setup
```

Ou no shell: `claude plugin install orchestrator-kit --marketplace Batatonez/claude-setup`.

O marketplace se chama `claude-setup`; o plugin, `orchestrator-kit` (o Claude Code reserva para a Anthropic nomes de plugin que começam com `claude-`). Depois, no projeto, chame `/orchestrator-kit:claude-setup` (`/claude-setup` também funciona se nenhuma outra skill tiver esse nome). Para ter o plugin nas sessões na nuvem, adicione o marketplace `Batatonez/claude-setup` na sua conta em [claude.ai/customize/plugins](https://claude.ai/customize/plugins) e abra uma sessão nova.

**(b) Pedindo a um Claude**, em qualquer sessão (inclusive na nuvem), com o prompt do topo desta seção. O Claude:

1. clona o repositório numa pasta temporária e roda o instalador na **raiz do repositório do projeto atual** (não num projeto de teste);
2. faz commit e push dos arquivos gerados na branch de trabalho;
3. avisa que as skills e plugins só aparecem numa sessão nova;
4. na nuvem, entrega a lista dos marketplaces para você adicionar uma vez por conta em claude.ai/customize/plugins.

**(c) Pelo terminal**, na raiz do projeto:

```bash
git clone --depth 1 https://github.com/Batatonez/claude-setup ~/claude-setup
bash ~/claude-setup/install.sh
```

```powershell
git clone --depth 1 https://github.com/Batatonez/claude-setup $HOME\claude-setup
powershell -ExecutionPolicy Bypass -File $HOME\claude-setup\install.ps1
```

Opções: `--force` / `-Force` sobrescreve agentes e skills (nunca a memória); `--no-media` / `-NoMedia` pula yt-dlp e ffmpeg; `--no-plugins` / `-NoPlugins` pula a instalação dos plugins pela CLI.

Depois de instalar, abra o Claude Code no projeto e faça o **Passo 0**:
1. `codex --version` e login (`codex login`; na nuvem, `codex login --device-auth`).
2. Teste cada modelo: `codex exec --ephemeral -m gpt-6-luna "Responda apenas: OK"` (e `gpt-6.2-sol`, `gpt-6.3-astra`). Anote no `docs/DELEGATION_LOG.md`.
3. Abra `/model` e confira que o Fable não aparece.

Na nuvem, a rede do ambiente precisa liberar `auth.openai.com`, `api.openai.com` e `chatgpt.com` para o Codex, e `github.com` para os plugins.

## Plugins

Instalados pelo `install.sh`/`install.ps1` (CLI `claude plugin`) e declarados no `.claude/settings.json`, então o Claude Code no seu computador também oferece instalar ao confiar no projeto. Na nuvem o plugin instalado pela CLI some quando o container é reciclado, e rodar o instalador de novo não faz os plugins aparecerem na sessão que está aberta (a lista é carregada só no início). Para tê-los em toda sessão na nuvem, adicione **uma vez por conta**, em [claude.ai/customize/plugins](https://claude.ai/customize/plugins), estes marketplaces (formato `owner/repo`):

```
heygen-com/hyperframes
anthropics/claude-plugins-official
morluto/rea
latent-spaces/brag
haider-nawaz/liquid-glass-skill
bradautomates/claude-video
goul4rt/lgpd-skills
```

Sem isso, os 7 plugins não aparecem nas sessões na nuvem (as 6 skills de `.claude/skills/` aparecem mesmo assim). Depois de adicionar, abra uma sessão nova. Nenhum código de plugin é copiado para este repositório: cada marketplace de terceiro aponta para o repositório original, **fixado no commit** abaixo. Para atualizar, leia o código do commit novo antes de trocar o SHA.

| Plugin | O que faz | Fonte (commit fixado) |
|---|---|---|
| `hyperframes` | Vídeos feitos em HTML e renderizados: vídeos de lançamento, explicações, legendas, gráficos | [heygen-com/hyperframes](https://github.com/heygen-com/hyperframes) (`32f562bbd00de00b0aa68acd5621fd00a7b4e0de`) |
| `security-guidance` | Avisos de segurança ao editar e revisão do diff (injeção, XSS, SSRF, segredos no código e mais) | [anthropics/claude-plugins-official](https://github.com/anthropics/claude-plugins-official) (marketplace oficial, sem SHA fixo) |
| `rea` | Engenharia reversa: binários, apps, bundles JavaScript, páginas web e runtimes | [morluto/rea](https://github.com/morluto/rea) (`a6f98e733eb0efd9b62b740fb9d847c098925e99`) |
| `brag` | Transforma o projeto num vídeo curto de lançamento | [latent-spaces/brag](https://github.com/latent-spaces/brag) (`669ab9286aa28b6c3ee30e75f181ee74319d012a`) |
| `liquid-glass` | Apps Apple com o design Liquid Glass em SwiftUI | [haider-nawaz/liquid-glass-skill](https://github.com/haider-nawaz/liquid-glass-skill) (`2c1b2789c30dc2c9208f3b9a3811d42480714577`) |
| `watch` | Assiste a um vídeo (link ou arquivo): baixa com yt-dlp, extrai quadros com ffmpeg e pega a transcrição | [bradautomates/claude-video](https://github.com/bradautomates/claude-video) (`03ceb42f7fa2c4439aca01752118044baabffb8f`) |
| `lgpd-skills` | Auditoria e implementação de LGPD no código e na documentação | [goul4rt/lgpd-skills](https://github.com/goul4rt/lgpd-skills) (`b69d2b0f0c373b520944676803776ea35c31902f`) |

A transcrição local por WhisperX da `watch` é opcional e não é instalada aqui; sem ela, a skill usa as legendas do vídeo.

## Skills

| Skill | Para quê |
|---|---|
| `claude-setup` | Instala tudo isto no projeto. Vem no plugin `orchestrator-kit` e o instalador também copia para `.claude/skills/`, para funcionar na nuvem. |
| `unslop` | Tira a cara de "gerado por IA" das telas. Obrigatória em toda tela nova. |
| `apple-design` | Interfaces fluidas no estilo Apple: molas, gestos, materiais, tipografia. |
| `motion-principles` | 19 princípios de UX e animação, com checklist de auditoria. |
| `search-first` | Pesquisar o que já existe antes de escrever código novo. |
| `xtool` | Compilar e instalar apps iOS com o xtool, sem Mac. |

Fontes e licenças em [`CREDITS.md`](CREDITS.md).

## Licença

MIT ([`LICENSE`](LICENSE)). As skills de terceiros mantêm a licença original ([`CREDITS.md`](CREDITS.md)).
