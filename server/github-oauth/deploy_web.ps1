<#
.SYNOPSIS
    Build ExMind Web release bundle with matching version.json and optionally deploy atomically via SSH/SCP.

.EXAMPLE
    .\server\github-oauth\deploy_web.ps1 -Version '1.0.0' -Notes 'Compact thumbnails & auto-update'
    .\server\github-oauth\deploy_web.ps1 -Version '1.0.0' -Upload
#>
[CmdletBinding()]
param(
    [string]$Version = '1.0.0',
    [string]$BuildId = '',
    [string]$Notes = '',
    [switch]$Upload,
    [string]$RemoteHost = 'gcp@35.212.152.180',
    [string]$RemoteDir = '/srv/exmind-web',
    [string]$SshKey = (Join-Path $HOME '.ssh\id_ed25519')
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$webOutDir = Join-Path $repoRoot 'build\web'

if ([string]::IsNullOrWhiteSpace($BuildId)) {
    $timestamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
    $gitSha = 'local'
    try {
        $shaOut = & git -C $repoRoot rev-parse --short=7 HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($shaOut)) {
            $gitSha = $shaOut.Trim()
        }
    } catch {
        $gitSha = 'local'
    }
    $BuildId = "$timestamp-$gitSha"
}

$builtAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

Write-Host "[ExMind Web] Building version=$Version buildId=$BuildId builtAt=$builtAt" -ForegroundColor Cyan

Push-Location $repoRoot
try {
    & flutter build web --release --no-wasm-dry-run `
        "--dart-define=EXMIND_APP_VERSION=$Version" `
        "--dart-define=EXMIND_BUILD_ID=$BuildId" `
        "--dart-define=EXMIND_BUILT_AT=$builtAt"
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build web failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

if (-not (Test-Path $webOutDir)) {
    throw "Expected web build directory not found: $webOutDir"
}

$manifestObj = [ordered]@{
    version = $Version
    buildId = $BuildId
    builtAt = $builtAt
    notes   = $Notes
}
$manifestJson = ($manifestObj | ConvertTo-Json -Depth 4) + "`n"
$manifestPath = Join-Path $webOutDir 'version.json'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($manifestPath, $manifestJson, $utf8NoBom)

Write-Host "[ExMind Web] Wrote manifest: $manifestPath" -ForegroundColor Green
Write-Host $manifestJson.TrimEnd()

# 清理 Web 端未使用的冗余大文件（pdfium.wasm 5.1MB、skwasm/wimp 与 .symbols 调试符号），加速打包与部署
$pruneRelPaths = @(
    'assets\packages\pdfrx\assets\pdfium.wasm',
    'canvaskit\skwasm.js',
    'canvaskit\skwasm.wasm',
    'canvaskit\skwasm.js.symbols',
    'canvaskit\skwasm_heavy.js',
    'canvaskit\skwasm_heavy.wasm',
    'canvaskit\skwasm_heavy.js.symbols',
    'canvaskit\wimp.js',
    'canvaskit\wimp.wasm',
    'canvaskit\wimp.js.symbols'
)
foreach ($rel in $pruneRelPaths) {
    $full = Join-Path $webOutDir $rel
    if (Test-Path $full) {
        Remove-Item -LiteralPath $full -Force -ErrorAction SilentlyContinue
    }
}

# 生成 Brotli-11 / Zstd-19 / Gzip-9 静态预压缩文件，供 Caddy precompressed 直接零 CPU 投递
$precompressScript = Join-Path $repoRoot 'tool\precompress_web.py'
if (Test-Path $precompressScript) {
    $pyCmd = Get-Command python -ErrorAction SilentlyContinue
    if (-not $pyCmd) { $pyCmd = Get-Command python3 -ErrorAction SilentlyContinue }
    if ($pyCmd) {
        Write-Host "[ExMind Web] Precompressing static assets (br-11 / zstd-19 / gzip-9)..." -ForegroundColor Cyan
        & $pyCmd.Source $precompressScript $webOutDir --require-brotli
        if ($LASTEXITCODE -ne 0) {
            throw "precompress_web.py failed with exit code $LASTEXITCODE"
        }
    } else {
        Write-Warning '[ExMind Web] Python not found; skipping precompression.'
    }
}

if (-not $Upload) {
    Write-Host "[ExMind Web] Build complete (pass -Upload to deploy to $RemoteHost`:$RemoteDir)." -ForegroundColor Green
    exit 0
}

if (-not (Test-Path $SshKey)) {
    throw "SSH private key not found: $SshKey"
}

$safeId = $BuildId -replace '[^a-zA-Z0-9._-]', '_'
$localArchive = Join-Path ([System.IO.Path]::GetTempPath()) "exmind-web-$safeId.tar.gz"
$remoteArchive = "/tmp/exmind-web-$safeId.tar.gz"
$remoteStaging = "$RemoteDir.__staging_$safeId"
$remotePrev = "$RemoteDir.__prev_$safeId"

try {
    if (Test-Path $localArchive) {
        Remove-Item -LiteralPath $localArchive -Force
    }
    Write-Host "[ExMind Web] Packing $webOutDir -> $localArchive" -ForegroundColor Cyan
    & tar.exe -czf $localArchive -C $webOutDir .
    if ($LASTEXITCODE -ne 0) {
        throw "tar.exe failed with exit code $LASTEXITCODE"
    }

    Write-Host "[ExMind Web] Uploading bundle to $RemoteHost`:$remoteArchive" -ForegroundColor Cyan
    & scp -C -i $SshKey -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=10 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new $localArchive "$RemoteHost`:$remoteArchive"
    if ($LASTEXITCODE -ne 0) {
        throw "scp upload failed with exit code $LASTEXITCODE"
    }

    $remoteCmd = @(
        "set -euo pipefail",
        "sudo rm -rf '$remoteStaging' '$remotePrev'",
        "sudo mkdir -p '$remoteStaging'",
        "sudo tar -xzf '$remoteArchive' -C '$remoteStaging'",
        "rm -f '$remoteArchive'",
        "sudo chown -R root:caddy '$remoteStaging'",
        "sudo chmod -R a+rX '$remoteStaging'",
        "if [ -d '$RemoteDir' ]; then sudo mv '$RemoteDir' '$remotePrev'; fi",
        "sudo mv '$remoteStaging' '$RemoteDir'",
        "sudo rm -rf '$remotePrev'",
        "cat '$RemoteDir/version.json'"
    ) -join ' && '

    Write-Host "[ExMind Web] Performing atomic swap on $RemoteHost`:$RemoteDir" -ForegroundColor Cyan
    & ssh -i $SshKey -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=10 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=accept-new $RemoteHost $remoteCmd
    if ($LASTEXITCODE -ne 0) {
        throw "Remote atomic swap failed with exit code $LASTEXITCODE"
    }

    Write-Host "[ExMind Web] Deployment succeeded: v$Version ($BuildId)" -ForegroundColor Green
} finally {
    if (Test-Path $localArchive) {
        Remove-Item -LiteralPath $localArchive -Force -ErrorAction SilentlyContinue
    }
}
