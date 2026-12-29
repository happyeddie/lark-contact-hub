$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$CodexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME ".codex" }
$MarketplaceName = "lark-contact-hub"
$PluginName = "lark-contact-hub"
$PluginSrc = Join-Path $Root "plugins\$PluginName"
$PluginJson = Get-Content (Join-Path $PluginSrc ".codex-plugin\plugin.json") -Raw | ConvertFrom-Json
$PluginVersion = $PluginJson.version

$MarketplaceDir = Join-Path $CodexHome "local-marketplaces\$MarketplaceName"
$MarketplacePluginDir = Join-Path $MarketplaceDir "plugins\$PluginName"
$CacheDir = Join-Path $CodexHome "plugins\cache\$MarketplaceName\$PluginName\$PluginVersion"
$ConfigToml = Join-Path $CodexHome "config.toml"

Push-Location $Root
try {
    Write-Host "1/3 Building release single-binary MCP server..."
    cargo build --release

    New-Item -ItemType Directory -Force -Path (Join-Path $Root "bin") | Out-Null
    Copy-Item (Join-Path $Root "target\release\lark-contact-hub.exe") (Join-Path $Root "bin\lark-contact-hub.exe") -Force

    Write-Host "2/3 Assembling clean Codex local marketplace at $MarketplaceDir..."
    if (Test-Path $MarketplaceDir) { Remove-Item $MarketplaceDir -Recurse -Force }
    if (Test-Path $CacheDir) { Remove-Item $CacheDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $MarketplaceDir ".agents\plugins") | Out-Null
    New-Item -ItemType Directory -Force -Path $MarketplacePluginDir | Out-Null
    New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null

    Copy-Item (Join-Path $Root ".agents\plugins\marketplace.json") (Join-Path $MarketplaceDir ".agents\plugins\marketplace.json") -Force
    Copy-Item (Join-Path $PluginSrc "*") $MarketplacePluginDir -Recurse -Force
    Copy-Item (Join-Path $Root "bin\lark-contact-hub.exe") (Join-Path $MarketplacePluginDir "bin\lark-contact-hub.exe") -Force
    Copy-Item (Join-Path $MarketplacePluginDir "*") $CacheDir -Recurse -Force

    Write-Host "3/3 Registering local marketplace & enabling plugin in $ConfigToml..."
    New-Item -ItemType Directory -Force -Path $CodexHome | Out-Null
    if (-not (Test-Path $ConfigToml)) { New-Item -ItemType File -Path $ConfigToml | Out-Null }

    $text = Get-Content $ConfigToml -Raw
    if ($null -eq $text) { $text = "" }
    $escapedSource = $MarketplaceDir.Replace("\", "\\")

    function Upsert-TomlSection([string]$doc, [string]$header, [string]$body) {
        $escapedHeader = [regex]::Escape($header)
        $pattern = "(?ms)^$escapedHeader\r?\n.*?(?=^\[|\z)"
        $block = "$header`n$body`n`n"
        if ([regex]::IsMatch($doc, $pattern)) {
            return [regex]::Replace($doc, $pattern, $block, 1)
        }
        if ($doc -and -not $doc.EndsWith("`n")) { $doc += "`n" }
        if ($doc -and -not $doc.EndsWith("`n`n")) { $doc += "`n" }
        return $doc + $block
    }

    $text = Upsert-TomlSection $text "[marketplaces.$MarketplaceName]" "source_type = `"local`"`nsource = `"$escapedSource`""
    $text = Upsert-TomlSection $text "[plugins.`"$PluginName@$MarketplaceName`"]" "enabled = true"
    Set-Content -Path $ConfigToml -Value $text -Encoding UTF8

    Write-Host ""
    Write-Host "Done! Installed Codex plugin '$PluginName@$MarketplaceName' (v$PluginVersion)."
    Write-Host "Restart Codex, then type '@LarkContact' in the Codex composer to search Feishu contacts & groups."
} finally {
    Pop-Location
}
