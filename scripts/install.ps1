$ErrorActionPreference = "Stop"

$Repo = "levelio/lark-contact-hub"
$Ref = if ($env:LARK_CONTACT_HUB_REF) { $env:LARK_CONTACT_HUB_REF } else { "main" }
$MarketplaceName = "lark-contact-hub"
$PluginName = "lark-contact-hub"
$CodexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME ".codex" }
$ConfigToml = Join-Path $CodexHome "config.toml"

if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
    Write-Warning "Node.js 18+ was not found in PATH. Install Node.js so Codex can run the plugin launcher."
}
if (-not (Get-Command lark-cli -ErrorAction SilentlyContinue)) {
    Write-Host "Note: lark-cli not detected yet. Install it with:"
    Write-Host "  npm install -g @larksuite/cli"
    Write-Host "  lark-cli config init --new"
}

$CodexCmd = Get-Command codex -ErrorAction SilentlyContinue
if ($CodexCmd) {
    Write-Host "Detected Codex CLI ($($CodexCmd.Source)) — installing via native Codex marketplace..."
    New-Item -ItemType Directory -Force -Path $CodexHome | Out-Null
    $hasSection = (Test-Path $ConfigToml) -and ((Get-Content $ConfigToml -Raw) -match "(?m)^\[marketplaces\.$([regex]::Escape($MarketplaceName))\]")
    if ($hasSection) {
        $rawCfg = Get-Content $ConfigToml -Raw
        if ($rawCfg -match "(?ms)^\[marketplaces\.$([regex]::Escape($MarketplaceName))\]\r?\n[^[]*?source_type\s*=\s*`"local`"") {
            & $CodexCmd.Source plugin remove "$PluginName@$MarketplaceName" 2>$null | Out-Null
            & $CodexCmd.Source plugin marketplace remove $MarketplaceName 2>$null | Out-Null
            & $CodexCmd.Source plugin marketplace add $Repo --ref $Ref
        } else {
            & $CodexCmd.Source plugin marketplace upgrade $MarketplaceName
            if ($LASTEXITCODE -ne 0) {
                & $CodexCmd.Source plugin marketplace remove $MarketplaceName 2>$null | Out-Null
                & $CodexCmd.Source plugin marketplace add $Repo --ref $Ref
            }
        }
    } else {
        & $CodexCmd.Source plugin marketplace add $Repo --ref $Ref
    }
    & $CodexCmd.Source plugin add "$PluginName@$MarketplaceName"
} else {
    Write-Host "Codex CLI not found in PATH — installing directly into $CodexHome (works with Codex / ChatGPT Desktop app)..."
    $TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("lark-contact-hub-" + [System.Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $TmpDir | Out-Null
    try {
        $ZipUrl = "https://github.com/$Repo/archive/refs/heads/$Ref.zip"
        $ZipPath = Join-Path $TmpDir "repo.zip"
        Write-Host "1/3 Downloading plugin bundle from $ZipUrl..."
        Invoke-WebRequest -Uri $ZipUrl -OutFile $ZipPath -UseBasicParsing
        Expand-Archive -Path $ZipPath -DestinationPath $TmpDir -Force

        $SrcRoot = (Get-ChildItem -Path $TmpDir -Directory | Select-Object -First 1).FullName
        $PluginSrc = Join-Path $SrcRoot "plugins\$PluginName"
        $PluginJsonPath = Join-Path $PluginSrc ".codex-plugin\plugin.json"
        if (-not (Test-Path $PluginJsonPath)) {
            throw "plugin.json not found in downloaded archive."
        }
        $PluginVersion = ((Get-Content $PluginJsonPath -Raw | ConvertFrom-Json).version).Trim()

        $MpRoot = Join-Path $CodexHome ".tmp\marketplaces\$MarketplaceName"
        $PluginCacheBase = Join-Path $CodexHome "plugins\cache\$MarketplaceName\$PluginName"
        $CacheDir = Join-Path $PluginCacheBase $PluginVersion

        Write-Host "2/3 Copying plugin files (v$PluginVersion) into Codex cache..."
        if (Test-Path $MpRoot) { Remove-Item $MpRoot -Recurse -Force }
        if (Test-Path $PluginCacheBase) { Remove-Item $PluginCacheBase -Recurse -Force }
        New-Item -ItemType Directory -Force -Path (Join-Path $MpRoot ".agents\plugins") | Out-Null
        New-Item -ItemType Directory -Force -Path (Join-Path $MpRoot "plugins\$PluginName") | Out-Null
        New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null

        Copy-Item (Join-Path $SrcRoot ".agents\plugins\marketplace.json") (Join-Path $MpRoot ".agents\plugins\marketplace.json") -Force
        Get-ChildItem -Path $PluginSrc -Force | Copy-Item -Destination (Join-Path $MpRoot "plugins\$PluginName") -Recurse -Force
        Get-ChildItem -Path $PluginSrc -Force | Copy-Item -Destination $CacheDir -Recurse -Force

        Write-Host "3/3 Registering GitHub marketplace & enabling plugin in $ConfigToml..."
        New-Item -ItemType Directory -Force -Path $CodexHome | Out-Null
        if (-not (Test-Path $ConfigToml)) { New-Item -ItemType File -Path $ConfigToml | Out-Null }

        $doc = Get-Content $ConfigToml -Raw
        if ($null -eq $doc) { $doc = "" }

        function Upsert-TomlSection([string]$text, [string]$header, [string]$body) {
            $escaped = [regex]::Escape($header)
            $pattern = "(?ms)^$escaped\r?\n.*?(?=^\[|\z)"
            $block = "$header`n$body`n`n"
            if ([regex]::IsMatch($text, $pattern)) {
                return [regex]::Replace($text, $pattern, $block, 1)
            }
            if ($text -and -not $text.EndsWith("`n")) { $text += "`n" }
            if ($text -and -not $text.EndsWith("`n`n")) { $text += "`n" }
            return $text + $block
        }

        $doc = Upsert-TomlSection $doc "[marketplaces.$MarketplaceName]" "source_type = `"git`"`nsource = `"https://github.com/$Repo.git`"`nref = `"$Ref`""
        $doc = Upsert-TomlSection $doc "[plugins.`"$PluginName@$MarketplaceName`"]" "enabled = true"
        [System.IO.File]::WriteAllText($ConfigToml, $doc, [System.Text.UTF8Encoding]::new($false))
    } finally {
        if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }
    }
}

Write-Host ""
Write-Host "Done! LarkContact ($PluginName@$MarketplaceName) is installed."
Write-Host "Next steps:"
Write-Host "  1. Restart Codex / ChatGPT Desktop app"
Write-Host "  2. Open Plugins -> LarkContact -> Auth & Settings -> Authorize"
Write-Host "  3. Type '@LarkContact' in the composer to search Feishu contacts & groups"
