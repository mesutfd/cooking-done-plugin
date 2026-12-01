$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$installer = [ScriptBlock]::Create((Get-Content -LiteralPath (Join-Path $repo 'install.ps1') -Raw))
$scratch = Join-Path ([IO.Path]::GetTempPath()) "CookingDone installer $([Guid]::NewGuid())"
$savedEnvironment = @{}
foreach ($name in @('PATH', 'LOCALAPPDATA', 'PROCESSOR_ARCHITECTURE', 'PROCESSOR_ARCHITEW6432')) {
    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
}

function Invoke-WebRequest {
    param([switch]$UseBasicParsing, [int]$TimeoutSec, [string]$Uri, [string]$OutFile)

    $asset = [IO.Path]::GetFileName(([Uri]$Uri).AbsolutePath)
    if ($asset -notlike "*-windows-$($case.Bundle).zip") {
        throw "Expected the Windows $($case.Bundle) bundle, got $asset."
    }
    Copy-Item -LiteralPath (Join-Path $repo "dist/$asset") -Destination $OutFile
}

function Start-Process {
    param([string]$FilePath)

    if (-not $FilePath.StartsWith('codex://plugins/cooking-done?marketplacePath=')) {
        throw "Unexpected Codex plugin link: $FilePath"
    }
}

try {
    $env:PATH = ''
    foreach ($case in @(
        @{ Process = 'ARM64'; Native = $null; Bundle = 'arm64' }
        @{ Process = 'AMD64'; Native = $null; Bundle = 'amd64' }
        @{ Process = 'x86'; Native = 'ARM64'; Bundle = 'arm64' }
    )) {
        $env:PROCESSOR_ARCHITECTURE = $case.Process
        $env:PROCESSOR_ARCHITEW6432 = $case.Native
        $env:LOCALAPPDATA = Join-Path $scratch $case.Process
        & $installer codex
        $root = Join-Path $env:LOCALAPPDATA 'CookingDonePlugin'
        $marketplace = Get-Content -LiteralPath (Join-Path $root '.agents/plugins/marketplace.json') -Raw | ConvertFrom-Json
        $plugin = Join-Path $root $marketplace.plugins[0].source.path
        if (-not (Test-Path -LiteralPath (Join-Path $plugin 'hooks/cooking-done.exe') -PathType Leaf)) {
            throw 'The Windows executable is missing from the registered plugin folder.'
        }
    }
} finally {
    foreach ($name in $savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name])
    }
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
