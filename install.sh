#!/usr/bin/env bash
# Instala o claude-setup no projeto do diretório atual (Linux, macOS, Git Bash).
# Uso: bash /caminho/do/claude-setup/install.sh [--force] [--no-media] [--no-plugins]
#   --force       sobrescreve agentes e skills já existentes no projeto
#   --no-media    não instala yt-dlp e ffmpeg
#   --no-plugins  não instala os plugins pela CLI do Claude (o settings.json continua)
# Idempotente: rodar de novo só atualiza o bloco entre os marcadores e completa o que faltar.

set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="$(pwd)"
FORCE=0
MEDIA=1
PLUGINS=1
START='<!-- claude-setup:start -->'
END='<!-- claude-setup:end -->'
SKILLS=(claude-setup unslop apple-design search-first xtool motion-principles)

for arg in "$@"; do
    case "$arg" in
        --force) FORCE=1 ;;
        --media) MEDIA=1 ;;
        --no-media) MEDIA=0 ;;
        --no-plugins) PLUGINS=0 ;;
        -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
        *) printf 'Opção desconhecida: %s\n' "$arg" >&2; exit 2 ;;
    esac
done

if [[ "$TARGET" == "$SRC" ]]; then
    printf 'Rode o instalador de dentro do projeto, não da pasta do claude-setup.\n' >&2
    exit 1
fi

warn() { printf 'Aviso: %s\n' "$*" >&2; }
step() { printf '== %s\n' "$*"; }

# Põe o bloco no topo do arquivo; se os marcadores já existem, troca só o que está entre eles.
upsert_block() {
    local file="$1" block="$2" tmp
    tmp="$(mktemp)"
    if [[ ! -f "$file" ]]; then
        cp "$block" "$file"
        printf 'Criado: %s\n' "${file#"$TARGET"/}"
        rm -f "$tmp"
        return
    fi
    if grep -qF "$START" "$file"; then
        awk -v start="$START" -v end="$END" -v bf="$block" '
            BEGIN { while ((getline line < bf) > 0) blk = blk line "\n" }
            !done && index($0, start) { printf "%s", blk; skip = 1; next }
            skip { if (index($0, end)) { skip = 0; done = 1 }; next }
            { print }
        ' "$file" > "$tmp"
        printf 'Bloco atualizado: %s\n' "${file#"$TARGET"/}"
    else
        { cat "$block"; printf '\n'; cat "$file"; } > "$tmp"
        printf 'Bloco inserido no topo: %s\n' "${file#"$TARGET"/}"
    fi
    cat "$tmp" > "$file"
    rm -f "$tmp"
}

# Copia um arquivo sem sobrescrever (a não ser com --force).
copy_file() {
    local from="$1" to="$2"
    if [[ -e "$to" && "$FORCE" != 1 ]]; then
        return
    fi
    mkdir -p "$(dirname "$to")"
    cp "$from" "$to"
    printf 'Copiado: %s\n' "${to#"$TARGET"/}"
}

copy_tree() {
    local from="$1" to="$2" f
    while IFS= read -r -d '' f; do
        copy_file "$f" "$to/${f#"$from"/}"
    done < <(find "$from" -type f -print0)
}

merge_settings() {
    local template="$SRC/templates/.claude/settings.json" target="$TARGET/.claude/settings.json" tmp
    mkdir -p "$TARGET/.claude"
    if [[ ! -f "$target" ]]; then
        cp "$template" "$target"
        printf 'Criado: .claude/settings.json\n'
        return
    fi
    if command -v python3 >/dev/null 2>&1; then
        python3 -I - "$template" "$target" <<'PY'
import json, sys

template_path, target_path = sys.argv[1], sys.argv[2]
with open(template_path, encoding="utf-8") as fh:
    template = json.load(fh)
with open(target_path, encoding="utf-8") as fh:
    target = json.load(fh)


def merge(dst, src):
    # Acrescenta o que falta; nunca apaga nem troca o que o projeto já tem.
    for key, value in src.items():
        if key not in dst:
            dst[key] = value
        elif isinstance(dst[key], dict) and isinstance(value, dict):
            merge(dst[key], value)
        elif isinstance(dst[key], list) and isinstance(value, list):
            dst[key] += [item for item in value if item not in dst[key]]


def banned(name):
    return isinstance(name, str) and ("fable" in name.lower() or name.lower() == "best")


merge(target, template)
target["availableModels"] = [m for m in target["availableModels"] if not banned(m)]
if banned(target.get("model")):
    target["model"] = template["model"]
with open(target_path, "w", encoding="utf-8") as fh:
    json.dump(target, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PY
    elif command -v jq >/dev/null 2>&1; then
        tmp="$(mktemp)"
        jq -s '
            def banned: type == "string" and ((ascii_downcase | test("fable")) or ascii_downcase == "best");
            .[0] as $t | .[1] as $p
            | ($t * $p)
            | .availableModels = ((($p.availableModels // []) + $t.availableModels) | unique | map(select(banned | not)))
            | if (.model | banned) then .model = $t.model else . end
        ' "$template" "$target" > "$tmp"
        cat "$tmp" > "$target"
        rm -f "$tmp"
    else
        warn "python3 e jq não encontrados: .claude/settings.json não foi mesclado. Mescle à mão a partir de templates/.claude/settings.json."
        return
    fi
    printf 'Mesclado: .claude/settings.json\n'
}

ensure_gitignore() {
    local file="$TARGET/.gitignore" line
    touch "$file"
    for line in '.orchestrator/' '.env'; do
        if ! grep -qxF "$line" "$file"; then
            if [[ -s "$file" && "$(tail -c 1 "$file")" != "" ]]; then
                printf '\n' >> "$file"
            fi
            printf '%s\n' "$line" >> "$file"
            printf '.gitignore: adicionado %s\n' "$line"
        fi
    done
}

# Instala um pacote de sistema com o gerenciador disponível.
pkg_install() {
    local pkg="$1" sudo=""
    if [[ "$(id -u 2>/dev/null || echo 1)" != 0 ]] && command -v sudo >/dev/null 2>&1; then
        sudo="sudo"
    fi
    if command -v brew >/dev/null 2>&1; then brew install "$pkg"
    elif command -v apt-get >/dev/null 2>&1; then $sudo apt-get install -y "$pkg"
    elif command -v pacman >/dev/null 2>&1; then $sudo pacman -S --needed --noconfirm "$pkg"
    elif command -v dnf >/dev/null 2>&1; then $sudo dnf install -y "$pkg"
    else return 1
    fi
}

setup_codex() {
    if ! command -v codex >/dev/null 2>&1; then
        if command -v npm >/dev/null 2>&1; then
            npm i -g @openai/codex || warn "Não foi possível instalar o Codex com npm."
        else
            warn "npm não encontrado. Instale o Node.js e rode: npm i -g @openai/codex"
        fi
    fi
    if command -v codex >/dev/null 2>&1; then
        printf 'Codex: %s\n' "$(codex --version 2>&1 | head -n 1)"
        if ! codex login status 2>&1 | grep -qiE 'logged in|logado|autenticado'; then
            printf 'Codex sem login. Rode: codex login (na nuvem: codex login --device-auth)\n'
        fi
    fi
}

setup_media() {
    if ! command -v yt-dlp >/dev/null 2>&1; then
        if command -v uv >/dev/null 2>&1; then uv tool install yt-dlp
        elif command -v pipx >/dev/null 2>&1; then pipx install yt-dlp
        elif command -v brew >/dev/null 2>&1; then brew install yt-dlp
        elif command -v python3 >/dev/null 2>&1; then python3 -m pip install --user yt-dlp
        else false
        fi || warn "Não foi possível instalar o yt-dlp."
    fi
    if ! command -v ffmpeg >/dev/null 2>&1; then
        pkg_install ffmpeg || warn "Não foi possível instalar o ffmpeg; instale pelo gerenciador de pacotes do sistema."
    fi
    command -v yt-dlp >/dev/null 2>&1 && printf 'yt-dlp: %s\n' "$(yt-dlp --version 2>&1 | head -n 1)"
    command -v ffmpeg >/dev/null 2>&1 && printf 'ffmpeg: %s\n' "$(ffmpeg -version 2>&1 | head -n 1)"
    return 0
}

# Lê os marketplaces e plugins do settings.json do claude-setup (uma linha por item, separada por tab).
plugin_manifest() {
    local settings="$SRC/templates/.claude/settings.json"
    if command -v python3 >/dev/null 2>&1; then
        python3 -I - "$settings" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
for name, spec in data.get("extraKnownMarketplaces", {}).items():
    src = spec.get("source", {})
    print("\t".join(["M", name, src.get("repo", ""), src.get("ref", "")]))
for plugin, enabled in data.get("enabledPlugins", {}).items():
    if enabled:
        print("\t".join(["P", plugin, "", ""]))
PY
    elif command -v jq >/dev/null 2>&1; then
        jq -r '(.extraKnownMarketplaces | to_entries[] | ["M", .key, (.value.source.repo // ""), (.value.source.ref // "")] | @tsv),
               (.enabledPlugins | to_entries[] | select(.value) | ["P", .key, "", ""] | @tsv)' "$settings"
    else
        return 1
    fi
}

# Marketplace de terceiro: clona e fixa no SHA do settings.json; sem o SHA, não instala nenhuma outra versão.
ensure_marketplace() {
    local name="$1" repo="$2" ref="$3" dir
    if claude plugin marketplace list 2>/dev/null | grep -qE "^[[:space:]]*>[[:space:]]+$name\$"; then
        printf 'Marketplace %s já adicionado.\n' "$name"
        return 0
    fi
    if [[ -z "$ref" ]]; then
        claude plugin marketplace add "$repo" >/dev/null && printf 'Marketplace %s adicionado.\n' "$name"
        return
    fi
    dir="$HOME/.cache/claude-setup/marketplaces/$name"
    mkdir -p "$(dirname "$dir")"
    if [[ ! -d "$dir/.git" ]]; then
        git clone --quiet --no-checkout "https://github.com/$repo" "$dir" || return 1
    fi
    git -C "$dir" cat-file -e "$ref^{commit}" 2>/dev/null || git -C "$dir" fetch --quiet origin "$ref" 2>/dev/null || git -C "$dir" fetch --quiet origin || true
    if ! git -C "$dir" checkout --quiet --detach "$ref" 2>/dev/null || [[ "$(git -C "$dir" rev-parse HEAD)" != "$ref" ]]; then
        warn "Não foi possível obter o commit $ref de $repo; marketplace $name pulado."
        return 1
    fi
    claude plugin marketplace add "$dir" >/dev/null && printf 'Marketplace %s adicionado no commit %s.\n' "$name" "$ref"
}

setup_plugins() {
    if ! command -v claude >/dev/null 2>&1; then
        warn "CLI do Claude não encontrada. Os plugins ficam no .claude/settings.json e o Claude Code oferece instalar ao confiar no projeto."
        return 0
    fi
    local manifest kind name repo ref installed
    manifest="$(plugin_manifest)" || { warn "python3 e jq não encontrados; plugins não instalados pela CLI."; return 0; }
    while IFS=$'\t' read -r kind name repo ref; do
        [[ "$kind" == M ]] && { ensure_marketplace "$name" "$repo" "$ref" || warn "Marketplace $name não adicionado."; }
    done <<<"$manifest"
    installed="$(claude plugin list 2>/dev/null || true)"
    while IFS=$'\t' read -r kind name repo ref; do
        [[ "$kind" == P ]] || continue
        if grep -qF "$name" <<<"$installed"; then
            printf 'Plugin %s já instalado.\n' "$name"
        elif claude plugin install "$name" --scope user >/dev/null; then
            printf 'Plugin %s instalado.\n' "$name"
        else
            warn "Não foi possível instalar o plugin $name."
        fi
    done <<<"$manifest"
}

step "Regras (CLAUDE.md e AGENTS.md)"
upsert_block "$TARGET/CLAUDE.md" "$SRC/templates/CLAUDE-block.md"
upsert_block "$TARGET/AGENTS.md" "$SRC/templates/AGENTS.md"

step "Workers e skills"
copy_tree "$SRC/templates/.claude/agents" "$TARGET/.claude/agents"
for skill in "${SKILLS[@]}"; do
    copy_tree "$SRC/skills/$skill" "$TARGET/.claude/skills/$skill"
done

step "Settings"
merge_settings

step "Memória"
# Memória nunca é sobrescrita, nem com --force.
FORCE_SAVED="$FORCE"; FORCE=0
copy_file "$SRC/templates/MEMORY.md" "$TARGET/MEMORY.md"
copy_file "$SRC/templates/docs/STATUS.md" "$TARGET/docs/STATUS.md"
copy_file "$SRC/templates/docs/DELEGATION_LOG.md" "$TARGET/docs/DELEGATION_LOG.md"
FORCE="$FORCE_SAVED"
ensure_gitignore

step "Codex"
setup_codex || true

if [[ "$MEDIA" == 1 ]]; then
    step "yt-dlp e ffmpeg"
    setup_media || true
fi

if [[ "$PLUGINS" == 1 ]]; then
    step "Plugins"
    setup_plugins || true
fi

printf '\nPronto. O que falta:\n'
printf '  1. Faça commit e push destes arquivos (.claude/, CLAUDE.md, AGENTS.md, MEMORY.md, docs/).\n'
printf '  2. Skills e plugins só aparecem numa SESSÃO NOVA (feche esta e abra outra no mesmo repositório e branch). É normal: a lista é carregada só no início da sessão.\n'
printf '  3. Na nuvem (claude.ai/code), cada sessão é um container novo: plugin instalado pela CLI some. Adicione UMA vez por conta, em claude.ai/customize/plugins, estes marketplaces:\n'
plugin_manifest 2>/dev/null | while IFS=$'\t' read -r kind name repo ref; do
    if [[ "$kind" == M ]]; then printf '       %s\n' "$repo"; fi
done
printf '     Sem isso os plugins não aparecem nas sessões na nuvem (as skills de .claude/skills/ aparecem mesmo assim).\n'
printf '  4. Na sessão nova, faça o Passo 0 (veja o README do claude-setup).\n'
