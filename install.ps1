# Instala o claude-setup no projeto do diretório atual (Windows PowerShell 5.1 ou PowerShell 7).
# Uso: powershell -ExecutionPolicy Bypass -File C:\caminho\claude-setup\install.ps1 [-Force] [-NoMedia] [-NoPlugins]
#   -Force      sobrescreve agentes e skills já existentes no projeto
#   -NoMedia    não instala yt-dlp e ffmpeg
#   -NoPlugins  não instala os plugins pela CLI do Claude (o settings.json continua)
# Idempotente: rodar de novo só atualiza o bloco entre os marcadores e completa o que faltar.

param(
    [switch]$Force,
    [switch]$Media,
    [switch]$NoMedia,
    [switch]$NoPlugins
)

$ErrorActionPreference = 'Stop'
$Src = $PSScriptRoot
$Target = (Get-Location).Path
$Start = '<!-- claude-setup:start -->'
$End = '<!-- claude-setup:end -->'
$Skills = @('claude-setup', 'unslop', 'apple-design', 'search-first', 'xtool', 'motion-principles')
$Utf8 = New-Object System.Text.UTF8Encoding $false

if ((Resolve-Path $Target).Path -eq (Resolve-Path $Src).Path) {
    Write-Error 'Rode o instalador de dentro do projeto, não da pasta do claude-setup.'
}

function Warn($msg) { Write-Warning $msg }
function Step($msg) { Write-Host "== $msg" }
function Has($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }
function Rel($path) { $path.Substring($Target.Length).TrimStart('\', '/') }
function ReadText($path) { [System.IO.File]::ReadAllText($path, $Utf8) }
function WriteText($path, $text) { [System.IO.File]::WriteAllText($path, $text, $Utf8) }

# Põe o bloco no topo do arquivo; se os marcadores já existem, troca só o que está entre eles.
function Update-Block($file, $blockFile) {
    $block = (ReadText $blockFile).TrimEnd() + "`n"
    if (-not (Test-Path $file)) {
        WriteText $file $block
        Write-Host "Criado: $(Rel $file)"
        return
    }
    $text = ReadText $file
    $i = $text.IndexOf($Start)
    $j = if ($i -ge 0) { $text.IndexOf($End, $i) } else { -1 }
    if ($i -ge 0 -and $j -ge 0) {
        $after = $text.Substring($j + $End.Length).TrimStart("`r").TrimStart("`n")
        WriteText $file ($text.Substring(0, $i) + $block + $after)
        Write-Host "Bloco atualizado: $(Rel $file)"
    } else {
        WriteText $file ($block + "`n" + $text)
        Write-Host "Bloco inserido no topo: $(Rel $file)"
    }
}

# Copia um arquivo sem sobrescrever (a não ser com -Force).
function Copy-NoClobber($from, $to, [bool]$overwrite) {
    if ((Test-Path $to) -and -not $overwrite) { return }
    New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null
    Copy-Item -LiteralPath $from -Destination $to -Force
    Write-Host "Copiado: $(Rel $to)"
}

function Copy-Tree($from, $to) {
    $base = (Resolve-Path $from).Path
    Get-ChildItem -LiteralPath $base -Recurse -File | ForEach-Object {
        Copy-NoClobber $_.FullName (Join-Path $to $_.FullName.Substring($base.Length + 1)) $Force.IsPresent
    }
}

function Test-Banned($name) {
    ($name -is [string]) -and (($name.ToLower() -like '*fable*') -or ($name.ToLower() -eq 'best'))
}

# Acrescenta o que falta; nunca apaga nem troca o que o projeto já tem.
function Merge-Json($dst, $src) {
    foreach ($prop in $src.PSObject.Properties) {
        $name = $prop.Name
        $existing = $dst.PSObject.Properties[$name]
        if (-not $existing) {
            $dst | Add-Member -NotePropertyName $name -NotePropertyValue $prop.Value
        } elseif ($existing.Value -is [System.Management.Automation.PSCustomObject] -and $prop.Value -is [System.Management.Automation.PSCustomObject]) {
            Merge-Json $existing.Value $prop.Value
        } elseif ($existing.Value -is [array] -and $prop.Value -is [array]) {
            $list = @($existing.Value)
            foreach ($item in $prop.Value) { if ($list -notcontains $item) { $list += $item } }
            $dst.$name = $list
        }
    }
}

function Merge-Settings {
    $template = Join-Path $Src 'templates/.claude/settings.json'
    $file = Join-Path $Target '.claude/settings.json'
    New-Item -ItemType Directory -Force -Path (Join-Path $Target '.claude') | Out-Null
    if (-not (Test-Path $file)) {
        Copy-Item $template $file
        Write-Host 'Criado: .claude/settings.json'
        return
    }
    $tpl = ReadText $template | ConvertFrom-Json
    $cur = ReadText $file | ConvertFrom-Json
    Merge-Json $cur $tpl
    $cur.availableModels = @($cur.availableModels | Where-Object { -not (Test-Banned $_) })
    if ($cur.PSObject.Properties['model'] -and (Test-Banned $cur.model)) { $cur.model = $tpl.model }
    WriteText $file (($cur | ConvertTo-Json -Depth 32) + "`n")
    Write-Host 'Mesclado: .claude/settings.json'
}

function Update-Gitignore {
    $file = Join-Path $Target '.gitignore'
    $text = if (Test-Path $file) { ReadText $file } else { '' }
    $lines = $text -split "`r?`n"
    foreach ($line in @('.orchestrator/', '.env')) {
        if ($lines -notcontains $line) {
            if ($text.Length -gt 0 -and -not $text.EndsWith("`n")) { $text += "`n" }
            $text += "$line`n"
            Write-Host ".gitignore: adicionado $line"
        }
    }
    WriteText $file $text
}

function Install-Codex {
    if (-not (Has 'codex')) {
        if (Has 'npm') {
            npm i -g @openai/codex
            if ($LASTEXITCODE -ne 0) { Warn 'Não foi possível instalar o Codex com npm.' }
        } else {
            Warn 'npm não encontrado. Instale o Node.js e rode: npm i -g @openai/codex'
        }
    }
    if (Has 'codex') {
        Write-Host "Codex: $(codex --version 2>&1 | Select-Object -First 1)"
        $status = (codex login status 2>&1) -join ' '
        if ($status -notmatch 'logged in|logado|autenticado') {
            Write-Host 'Codex sem login. Rode: codex login (na nuvem: codex login --device-auth)'
        }
    }
}

function Install-Media {
    if (-not (Has 'yt-dlp')) {
        if (Has 'winget') { winget install --id yt-dlp.yt-dlp -e --accept-source-agreements --accept-package-agreements }
        elseif (Has 'py') { py -m pip install --user yt-dlp }
        elseif (Has 'python') { python -m pip install --user yt-dlp }
        if (-not (Has 'yt-dlp')) { Warn 'yt-dlp não ficou no PATH (abra um terminal novo ou instale à mão).' }
    }
    if (-not (Has 'ffmpeg')) {
        if (Has 'winget') { winget install --id Gyan.FFmpeg -e --accept-source-agreements --accept-package-agreements }
        if (-not (Has 'ffmpeg')) { Warn 'ffmpeg não ficou no PATH (abra um terminal novo ou instale à mão).' }
    }
}

# Marketplace de terceiro: clona e fixa no SHA do settings.json; sem o SHA, não instala nenhuma outra versão.
function Add-Marketplace($name, $repo, $ref) {
    $list = (claude plugin marketplace list 2>$null) -join "`n"
    if ($list -match "(?m)^\s*>\s+$([regex]::Escape($name))\s*$") {
        Write-Host "Marketplace $name já adicionado."
        return
    }
    if (-not $ref) {
        claude plugin marketplace add $repo | Out-Null
        Write-Host "Marketplace $name adicionado."
        return
    }
    $dir = Join-Path $HOME ".cache/claude-setup/marketplaces/$name"
    if (-not (Test-Path (Join-Path $dir '.git'))) {
        New-Item -ItemType Directory -Force -Path (Split-Path $dir) | Out-Null
        git clone --quiet --no-checkout "https://github.com/$repo" $dir
    }
    git -C $dir fetch --quiet origin $ref 2>$null
    if ($LASTEXITCODE -ne 0) { git -C $dir fetch --quiet origin 2>$null }
    git -C $dir checkout --quiet --detach $ref 2>$null
    if ((git -C $dir rev-parse HEAD 2>$null) -ne $ref) {
        Warn "Não foi possível obter o commit $ref de $repo; marketplace $name pulado."
        return
    }
    claude plugin marketplace add $dir | Out-Null
    Write-Host "Marketplace $name adicionado no commit $ref."
}

function Install-Plugins {
    if (-not (Has 'claude')) {
        Warn 'CLI do Claude não encontrada. Os plugins ficam no .claude/settings.json e o Claude Code oferece instalar ao confiar no projeto.'
        return
    }
    $settings = ReadText (Join-Path $Src 'templates/.claude/settings.json') | ConvertFrom-Json
    foreach ($m in $settings.extraKnownMarketplaces.PSObject.Properties) {
        try { Add-Marketplace $m.Name $m.Value.source.repo $m.Value.source.ref } catch { Warn "Marketplace $($m.Name) não adicionado: $_" }
    }
    $installed = (claude plugin list 2>$null) -join "`n"
    foreach ($p in $settings.enabledPlugins.PSObject.Properties) {
        if (-not $p.Value) { continue }
        if ($installed.Contains($p.Name)) { Write-Host "Plugin $($p.Name) já instalado."; continue }
        claude plugin install $p.Name --scope user | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Host "Plugin $($p.Name) instalado." } else { Warn "Não foi possível instalar o plugin $($p.Name)." }
    }
}

Step 'Regras (CLAUDE.md e AGENTS.md)'
Update-Block (Join-Path $Target 'CLAUDE.md') (Join-Path $Src 'templates/CLAUDE-block.md')
Update-Block (Join-Path $Target 'AGENTS.md') (Join-Path $Src 'templates/AGENTS.md')

Step 'Workers e skills'
Copy-Tree (Join-Path $Src 'templates/.claude/agents') (Join-Path $Target '.claude/agents')
foreach ($s in $Skills) { Copy-Tree (Join-Path $Src "skills/$s") (Join-Path $Target ".claude/skills/$s") }

Step 'Settings'
Merge-Settings

Step 'Memória'
# Memória nunca é sobrescrita, nem com -Force.
Copy-NoClobber (Join-Path $Src 'templates/MEMORY.md') (Join-Path $Target 'MEMORY.md') $false
Copy-NoClobber (Join-Path $Src 'templates/docs/STATUS.md') (Join-Path $Target 'docs/STATUS.md') $false
Copy-NoClobber (Join-Path $Src 'templates/docs/DELEGATION_LOG.md') (Join-Path $Target 'docs/DELEGATION_LOG.md') $false
Update-Gitignore

$ErrorActionPreference = 'Continue'
Step 'Codex'
Install-Codex

if (-not $NoMedia) {
    Step 'yt-dlp e ffmpeg'
    Install-Media
}

if (-not $NoPlugins) {
    Step 'Plugins'
    Install-Plugins
}

Write-Host ''
Write-Host 'Pronto. O que falta:'
Write-Host '  1. Faça commit e push destes arquivos (.claude/, CLAUDE.md, AGENTS.md, MEMORY.md, docs/).'
Write-Host '  2. Skills e plugins só aparecem numa SESSÃO NOVA (feche esta e abra outra no mesmo repositório e branch). É normal: a lista é carregada só no início da sessão.'
Write-Host '  3. Na nuvem (claude.ai/code), cada sessão é um container novo: plugin instalado pela CLI some. Adicione UMA vez por conta, em claude.ai/customize/plugins, estes marketplaces:'
$marketplaces = ReadText (Join-Path $Src 'templates/.claude/settings.json') | ConvertFrom-Json
foreach ($m in $marketplaces.extraKnownMarketplaces.PSObject.Properties) { Write-Host "       $($m.Value.source.repo)" }
Write-Host '     Sem isso os plugins não aparecem nas sessões na nuvem (as skills de .claude/skills/ aparecem mesmo assim).'
Write-Host '  4. Na sessão nova, faça o Passo 0 (veja o README do claude-setup).'
