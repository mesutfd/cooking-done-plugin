$ErrorActionPreference = 'Stop'

function Invoke-CookingDoneClient {
    param([string]$Executable, [string[]]$Arguments)

    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "The client command failed with exit code $LASTEXITCODE."
    }
}

function Register-CookingDoneMarketplace {
    param([string]$Client, [string]$Executable, [string]$Root, [string]$Bundle)

    # Windows PowerShell can turn redirected native stderr into error records.
    $ErrorActionPreference = 'Continue'
    $output = & $Executable plugin marketplace add $Root 2>&1 | Out-String
    $status = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($status -eq 0) { return }
    $remove = @('plugin', 'marketplace', 'remove', 'cooking-done-local')
    if ($Client -eq 'codex' -and $output -match "marketplace 'cooking-done-local' is already added from a different source") {
        $list = & $Executable plugin marketplace list
        if ($LASTEXITCODE -ne 0) { throw 'Could not list Codex marketplaces.' }
        $line = $list | Select-String '^cooking-done-local\s+' | Select-Object -First 1
        if (-not $line) { throw 'Could not locate the existing CookingDone marketplace.' }
        $oldRoot = $line.Line -replace '^cooking-done-local\s+', ''
        $manifest = '.agents/plugins/marketplace.json'
    } elseif ($Client -eq 'claude' -and $output -match 'Marketplace "cooking-done-local" is already added from a different source \(dir:(.+?)\)\. To use this source instead,') {
        $oldRoot = $Matches[1]
        $manifest = '.claude-plugin/marketplace.json'
        $remove += @('--scope', 'user')
    } else {
        throw $output.Trim()
    }

    $oldManifest = Join-Path $oldRoot $manifest
    $bundleManifest = Join-Path $Bundle $manifest
    if (-not (Test-Path -LiteralPath $oldManifest -PathType Leaf) -or
        (Get-FileHash -LiteralPath $oldManifest).Hash -ne (Get-FileHash -LiteralPath $bundleManifest).Hash) {
        throw "CookingDone is registered from a different marketplace. Review it with '$Client plugin marketplace list'."
    }

    Invoke-CookingDoneClient $Executable $remove
    try {
        Invoke-CookingDoneClient $Executable @('plugin', 'marketplace', 'add', $Root)
    } catch {
        & $Executable plugin marketplace add $oldRoot
        throw
    }
}

function Install-CookingDone {
    param([string]$Client)

    if ($Client -notin @('codex', 'claude') -or $args.Count -ne 0) {
        throw 'Usage: install.ps1 codex|claude'
    }
    $application = Get-Command $Client -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($Client -eq 'claude' -and -not $application) {
        throw 'Install Claude Code first, then rerun this command.'
    }
    if (-not $env:LOCALAPPDATA) {
        throw 'Use this installer in native Windows PowerShell. On macOS, Linux, or WSL, use install.sh.'
    }

    $version = '0.4.0'
    $bundleCommit = 'baf6111e38c3c39b2533f7fdfe6900e9d1586cf2'
    $repository = 'https://raw.githubusercontent.com/mesutfd/cooking-done-plugin'
    # WOW64 exposes the native architecture separately to a 32-bit process.
    $processor = $env:PROCESSOR_ARCHITEW6432
    if (-not $processor) { $processor = $env:PROCESSOR_ARCHITECTURE }
    switch ($processor) {
        'AMD64' {
            $architecture = 'amd64'
            $checksum = 'f6b6962f57d3a9780834911f15f281d363ba0847d2277dfbb57502fa3c634d19'
        }
        'ARM64' {
            $architecture = 'arm64'
            $checksum = '938aef1f10fc72e498726331c354be1e35912267d812f619bb036fe7abd422cc'
        }
        default { throw 'The Windows bundle requires an x64 or ARM64 PC.' }
    }

    $asset = "cooking-done-$version-windows-$architecture"
    $root = Join-Path $env:LOCALAPPDATA 'CookingDonePlugin'
    $bundles = Join-Path $root 'bundles'
    [void][IO.Directory]::CreateDirectory($bundles)
    $bundle = Get-ChildItem -LiteralPath $bundles -Directory -Filter "$asset.*" |
        Where-Object {
            $marker = Join-Path $_.FullName '.bundle-sha256'
            (Test-Path -LiteralPath $marker -PathType Leaf) -and
            ((Get-Content -LiteralPath $marker -Raw).Trim() -eq $checksum) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'plugins/cooking-done/hooks/cooking-done.exe') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'plugins/cooking-done/assets/microwave.wav') -PathType Leaf)
        } | Select-Object -First 1 -ExpandProperty FullName
    $download = $null
    $catalog = $null
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        if (-not $bundle) {
            $download = Join-Path $bundles "$asset.$([Guid]::NewGuid().ToString('N'))"
            [void][IO.Directory]::CreateDirectory($download)
            $archive = Join-Path $download 'bundle.zip'
            Write-Host "Downloading CookingDone $version for Windows $architecture..."
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -Uri "$repository/$bundleCommit/dist/$asset.zip" -OutFile $archive
            if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $checksum) {
                throw 'The downloaded ZIP failed its SHA-256 check.'
            }
            Expand-Archive -LiteralPath $archive -DestinationPath $download
            Remove-Item -LiteralPath $archive
            [IO.File]::WriteAllText((Join-Path $download '.bundle-sha256'), $checksum, $utf8)
            $bundle = $download
            $download = $null
        }

        $catalog = Join-Path $root ".catalogs.$([Guid]::NewGuid().ToString('N'))"
        [void][IO.Directory]::CreateDirectory($catalog)
        $relativeBundle = './bundles/' + (Split-Path -Path $bundle -Leaf)
        foreach ($manifest in @('.agents/plugins/marketplace.json', '.claude-plugin/marketplace.json')) {
            $contents = [IO.File]::ReadAllText((Join-Path $bundle $manifest))
            $temporary = Join-Path $catalog 'marketplace.json'
            [IO.File]::WriteAllText($temporary, $contents.Replace('./plugins/cooking-done', "$relativeBundle/plugins/cooking-done"), $utf8)
            $destination = Join-Path $root $manifest
            [void][IO.Directory]::CreateDirectory((Split-Path -Path $destination -Parent))
            Move-Item -LiteralPath $temporary -Destination $destination -Force
        }

        if ($application) {
            Register-CookingDoneMarketplace $Client $application.Source $root $bundle
        }
        if ($Client -eq 'claude') {
            Invoke-CookingDoneClient $application.Source @('plugin', 'install', 'cooking-done@cooking-done-local', '--scope', 'user')
            Write-Host 'Start a fresh Claude Code session or open a local session in the Code tab in Claude Desktop.'
        } else {
            if ($application) {
                Invoke-CookingDoneClient $application.Source @('plugin', 'add', 'cooking-done@cooking-done-local')
            } else {
                $marketplace = Join-Path $root '.agents/plugins/marketplace.json'
                $encodedPath = [Uri]::EscapeDataString($marketplace)
                $link = "codex://plugins/cooking-done?marketplacePath=$encodedPath"
                try {
                    Start-Process $link
                } catch {
                    throw "Open this plugin page in the ChatGPT desktop app: $link"
                }
                Write-Host 'Select Install in the ChatGPT desktop app.'
            }
            Write-Host 'Reopen Codex and review and trust the CookingDone UserPromptSubmit and Stop hooks.'
        }
        Write-Host "CookingDone files: $bundle"
    } finally {
        if ($download) { Remove-Item -LiteralPath $download -Recurse -Force }
        if ($catalog) { Remove-Item -LiteralPath $catalog -Recurse -Force }
    }
}

Install-CookingDone @args
