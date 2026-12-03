<#
.SYNOPSIS
Sets up the Zendesk MCP server for Claude Desktop and Claude Code.

.DESCRIPTION
Installs uv if it is missing, signs you in to Zendesk, and registers the server
with Claude Desktop and Claude Code. Safe to run again: it updates the existing
entry. Runs on Windows PowerShell 5.1 and on PowerShell 7 (Windows, macOS, Linux).

.PARAMETER Subdomain
Your Zendesk subdomain. For https://acme.zendesk.com this is "acme".

.PARAMETER ClientId
Identifier of the public OAuth client registered in Zendesk Admin Center.

.PARAMETER Source
Where uvx gets the server from.

.PARAMETER DesktopConfigPath
Claude Desktop's config file, if it is not in the default location.

.EXAMPLE
./install.ps1 -Subdomain acme -ClientId zendesk_mcp_server

.EXAMPLE
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/abdevnet/zendesk-mcp-server/main/install.ps1))) -Subdomain acme -ClientId zendesk_mcp_server
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Subdomain,
    [Parameter(Mandatory = $true)][string]$ClientId,
    [string]$Source = 'https://github.com/abdevnet/zendesk-mcp-server/archive/refs/heads/main.zip',
    [string]$DesktopConfigPath,
    [switch]$SkipSignIn,
    [switch]$SkipDesktop,
    [switch]$SkipClaudeCode
)

$ErrorActionPreference = 'Stop'

# uvx chooses the interpreter before it reads the project's requires-python when
# the source is a URL, so a newer default Python breaks the install unless the
# version is passed explicitly.
$pythonVersion = '3.12'

# $IsWindows does not exist on Windows PowerShell 5.1, which only runs on Windows.
$onWindows = ($PSVersionTable.PSVersion.Major -lt 6) -or $IsWindows

function Write-Step([string]$Message) {
    Write-Host ''
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Find-Uvx {
    $command = Get-Command uvx -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }

    $name = if ($onWindows) { 'uvx.exe' } else { 'uvx' }
    $candidate = Join-Path (Join-Path (Join-Path $HOME '.local') 'bin') $name
    if (Test-Path $candidate) { return $candidate }
    return $null
}

function Install-Uv {
    if ($onWindows) {
        Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
    }
    else {
        & sh -c 'curl -LsSf https://astral.sh/uv/install.sh | sh'
        if ($LASTEXITCODE -ne 0) { throw 'The uv installer failed.' }
    }
}

function Get-DesktopConfigPaths {
    if ($DesktopConfigPath) { return @($DesktopConfigPath) }
    if (-not $onWindows) {
        return @(Join-Path $HOME 'Library/Application Support/Claude/claude_desktop_config.json')
    }

    $paths = @()
    # The Microsoft Store build of Claude Desktop keeps its config inside its package
    # folder and does not read %APPDATA%\Claude, so look there first.
    $packages = Join-Path $env:LOCALAPPDATA 'Packages'
    if (Test-Path $packages) {
        foreach ($package in (Get-ChildItem -Path $packages -Directory -Filter '*Claude*' -ErrorAction SilentlyContinue)) {
            $folder = Join-Path (Join-Path (Join-Path $package.FullName 'LocalCache') 'Roaming') 'Claude'
            $paths += Join-Path $folder 'claude_desktop_config.json'
        }
    }
    $paths += Join-Path (Join-Path $env:APPDATA 'Claude') 'claude_desktop_config.json'
    return $paths
}

function Set-JsonProperty($Object, [string]$Name, $Value) {
    if ($Object.PSObject.Properties[$Name]) { $Object.$Name = $Value }
    else { $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

function Register-ClaudeDesktop([string]$Uvx) {
    $candidates = @(Get-DesktopConfigPaths)
    $found = @($candidates | Where-Object { Test-Path (Split-Path -Parent $_) })
    if ($found.Count -eq 0) {
        Write-Host 'Claude Desktop was not found. Skipped. Looked for its folder in:'
        foreach ($candidate in $candidates) { Write-Host "  $(Split-Path -Parent $candidate)" }
        Write-Host 'If Claude Desktop is installed, open it once and run this again with -SkipSignIn.'
        return $false
    }
    foreach ($path in $found) { Add-DesktopEntry $path $Uvx }
    return $true
}

function Add-DesktopEntry([string]$path, [string]$Uvx) {
    $config = New-Object PSObject
    if (Test-Path $path) {
        $text = [System.IO.File]::ReadAllText($path)
        if ($text.Trim()) {
            try { $config = $text | ConvertFrom-Json }
            catch { throw "Could not read $path as JSON, so it was left unchanged. Fix or remove the file and run this again." }
            $backup = "$path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
            Copy-Item -LiteralPath $path -Destination $backup
            Write-Host "Backed up the existing config to $backup"
        }
    }

    $entry = [ordered]@{
        command = $Uvx
        args    = @('--python', $pythonVersion, '--from', $Source, 'zendesk')
        env     = [ordered]@{ ZENDESK_SUBDOMAIN = $Subdomain; ZENDESK_CLIENT_ID = $ClientId }
    }
    if (-not $config.PSObject.Properties['mcpServers']) {
        $config | Add-Member -NotePropertyName mcpServers -NotePropertyValue (New-Object PSObject)
    }
    Set-JsonProperty $config.mcpServers 'zendesk' ([pscustomobject]$entry)

    # Set-Content -Encoding UTF8 writes a byte-order mark on Windows PowerShell 5.1.
    $json = $config | ConvertTo-Json -Depth 32
    [System.IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding $false))
    Write-Host "Added the zendesk server to $path"
}

function Register-ClaudeCode([string]$Uvx) {
    if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
        Write-Host 'Claude Code was not found. Skipped.'
        return
    }
    & claude mcp get zendesk *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host 'Claude Code already has a server named zendesk. Left unchanged.'
        Write-Host 'To replace it, run "claude mcp remove zendesk" and run this again.'
        return
    }
    & claude mcp add zendesk -s user -e "ZENDESK_SUBDOMAIN=$Subdomain" -e "ZENDESK_CLIENT_ID=$ClientId" '--' $Uvx --python $pythonVersion --from $Source zendesk
    if ($LASTEXITCODE -ne 0) { throw 'claude mcp add failed.' }
}

Write-Step 'Checking for uv'
$uvx = Find-Uvx
if (-not $uvx) {
    Write-Host 'uv is not installed. Installing it now.'
    Install-Uv
    $uvx = Find-Uvx
    if (-not $uvx) { throw 'uv was installed but uvx could not be found. Close this window, open a new one and run this again.' }
}
Write-Host "Using $uvx"

if (-not $SkipSignIn) {
    Write-Step 'Signing in to Zendesk (a browser window opens; click Allow)'
    $env:ZENDESK_SUBDOMAIN = $Subdomain
    $env:ZENDESK_CLIENT_ID = $ClientId
    & $uvx --python $pythonVersion --from $Source zendesk-auth
    if ($LASTEXITCODE -ne 0) { throw 'Zendesk sign-in did not finish. Nothing was added to Claude.' }
}

$desktopChanged = $false
if (-not $SkipDesktop) {
    Write-Step 'Adding the server to Claude Desktop'
    $desktopChanged = Register-ClaudeDesktop $uvx
}

if (-not $SkipClaudeCode) {
    Write-Step 'Adding the server to Claude Code'
    Register-ClaudeCode $uvx
}

Write-Step 'Done'
if ($desktopChanged) {
    Write-Host 'Quit Claude Desktop fully and open it again, then ask it about a Zendesk ticket.'
}
