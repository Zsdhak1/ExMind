<#
.SYNOPSIS
  校验 Flutter Windows Release 产物、补齐 MSVC C++ 运行时依赖，并使用 Inno Setup (ISCC) 打包 ExMind Windows 安装程序。

.DESCRIPTION
  本脚本同时供 GitHub Actions 流水线与本地构建调用：
  1. 严格校验 build\windows\x64\runner\Release 中的全部必需二进制与资源文件；
  2. 复制到干净暂存目录，并自动补齐 x64 MSVC 运行时 DLL（msvcp140.dll / vcruntime140.dll / vcruntime140_1.dll），
     确保安装程序在未预装 Visual C++ Redistributable 的 Windows 设备上也能正常启动；
  3. 调用 Inno Setup Compiler (ISCC.exe) 编译 windows\installer\exmind.iss；
     默认模式下若找不到 ISCC 或编译失败将立即报错并退出非零状态码（绝不跳过或伪造成功）；
  4. 校验生成的安装程序体积并输出 SHA-256 校验文件。
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$Version,

  [int]$BuildNumber = 0,

  [string]$ReleaseDir = 'build\windows\x64\runner\Release',

  [string]$OutputDir = 'dist\windows-installer',

  [string]$StageDir = 'build\windows\installer_stage',

  [string]$IssFile = 'windows\installer\exmind.iss',

  [switch]$StageOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-FullPath([string]$PathValue) {
  if ([System.IO.Path]::IsPathRooted($PathValue)) {
    return [System.IO.Path]::GetFullPath($PathValue)
  }
  return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $PathValue))
}

function Find-MsvcCrtDir {
  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (Test-Path $vswhere) {
    $vsPath = & $vswhere -latest -products * -property installationPath 2>$null
    if ($vsPath) {
      $redistRoot = Join-Path $vsPath 'VC\Redist\MSVC'
      if (Test-Path $redistRoot) {
        $crtDirs = Get-ChildItem -Path $redistRoot -Recurse -Directory -Filter 'Microsoft.VC14*.CRT' -ErrorAction SilentlyContinue |
          Where-Object { $_.FullName -match '\\x64\\' } |
          Sort-Object FullName -Descending
        if ($crtDirs) {
          return $crtDirs[0].FullName
        }
      }
    }
  }
  return $null
}

function Find-IsccExecutable {
  $cmd = Get-Command iscc -ErrorAction SilentlyContinue
  if ($cmd -and (Test-Path $cmd.Source)) {
    return $cmd.Source
  }
  $candidates = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe')
  )
  foreach ($cand in $candidates) {
    if ($cand -and (Test-Path $cand)) {
      return $cand
    }
  }
  return $null
}

$cleanVersion = $Version.Trim() -replace '^[vV]', ''
if ($cleanVersion -notmatch '^(?<maj>\d+)\.(?<min>\d+)\.(?<pat>\d+)(?:-(?<pre>[0-9A-Za-z.-]+))?$') {
  throw "Invalid SemVer version '$Version'. Expected e.g. '1.1.0' or '1.1.0-beta.1'."
}

$maj = [int]$Matches['maj']
$min = [int]$Matches['min']
$pat = [int]$Matches['pat']
$rev = [Math]::Max(0, [Math]::Min(65535, $BuildNumber))
$numericVersion = "$maj.$min.$pat.$rev"

$releaseFull = Resolve-FullPath $ReleaseDir
$stageFull = Resolve-FullPath $StageDir
$outputFull = Resolve-FullPath $OutputDir
$issFull = Resolve-FullPath $IssFile

Write-Host "[ExMind Installer] Version=$cleanVersion (Numeric=$numericVersion)"
Write-Host "[ExMind Installer] ReleaseDir=$releaseFull"
Write-Host "[ExMind Installer] StageDir=$stageFull"
Write-Host "[ExMind Installer] OutputDir=$outputFull"

if (-not (Test-Path $releaseFull)) {
  throw "Flutter Windows Release directory not found: $releaseFull. Run 'flutter build windows --release' first."
}
if (-not (Test-Path $issFull)) {
  throw "Inno Setup script not found: $issFull"
}

# 1. 严格校验核心运行依赖完整性
$requiredFiles = @(
  'exmind.exe',
  'exmind_updater.exe',
  'flutter_windows.dll',
  'aether_window_plugin.dll',
  'desktop_drop_plugin.dll',
  'flutter_secure_storage_windows_plugin.dll',
  'url_launcher_windows_plugin.dll',
  'pdfium.dll',
  'pdfrx_pdfium_gate.dll',
  'data\icudtl.dat',
  'data\app.so',
  'data\flutter_assets\AssetManifest.bin',
  'data\flutter_assets\FontManifest.json'
)

$missing = @()
foreach ($rel in $requiredFiles) {
  $full = Join-Path $releaseFull $rel
  if (-not (Test-Path $full)) {
    $missing += $rel
  }
}
if ($missing.Count -gt 0) {
  throw "Release bundle is incomplete; missing required runtime files: $($missing -join ', ')"
}

# 2. 准备干净的暂存目录并复制全部 Release 产物
if (Test-Path $stageFull) {
  Remove-Item -LiteralPath $stageFull -Recurse -Force
}
New-Item -ItemType Directory -Path $stageFull -Force | Out-Null
Copy-Item -Path (Join-Path $releaseFull '*') -Destination $stageFull -Recurse -Force

# 3. 补齐 MSVC x64 C++ 运行时 DLL（保证纯净 Windows 机器安装后可直接启动）
$crtDir = Find-MsvcCrtDir
$system32Dir = Join-Path $env:SystemRoot 'System32'
$mandatoryCrtDlls = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
$optionalCrtDlls = @('msvcp140_1.dll', 'msvcp140_2.dll', 'concrt140.dll')

foreach ($dll in ($mandatoryCrtDlls + $optionalCrtDlls)) {
  $destDll = Join-Path $stageFull $dll
  if (Test-Path $destDll) { continue }

  $srcDll = $null
  if ($crtDir) {
    $cand = Join-Path $crtDir $dll
    if (Test-Path $cand) { $srcDll = $cand }
  }
  if (-not $srcDll) {
    $sysCand = Join-Path $system32Dir $dll
    if (Test-Path $sysCand) { $srcDll = $sysCand }
  }
  if ($srcDll) {
    Copy-Item -LiteralPath $srcDll -Destination $destDll -Force
    Write-Host "[ExMind Installer] Bundled CRT runtime: $dll (from $(Split-Path -Parent $srcDll))"
  }
}

$missingCrt = @()
foreach ($dll in $mandatoryCrtDlls) {
  if (-not (Test-Path (Join-Path $stageFull $dll))) {
    $missingCrt += $dll
  }
}
if ($missingCrt.Count -gt 0) {
  throw "Required MSVC runtime DLLs could not be located for bundling: $($missingCrt -join ', ')"
}

$stagedFileCount = (Get-ChildItem -Path $stageFull -Recurse -File).Count
Write-Host "[ExMind Installer] Verified staged payload: $stagedFileCount files ready."

if ($StageOnly) {
  Write-Host '[ExMind Installer] StageOnly requested; skipping ISCC compilation.'
  exit 0
}

# 4. 查找并调用 Inno Setup Compiler（缺失时严格报错退出）
$isccPath = Find-IsccExecutable
if (-not $isccPath) {
  throw 'Inno Setup Compiler (ISCC.exe) not found. Install Inno Setup 6 before packaging the Windows installer.'
}

New-Item -ItemType Directory -Path $outputFull -Force | Out-Null

Write-Host "[ExMind Installer] Compiling setup executable via $isccPath ..."
& $isccPath `
  "/DAppVersion=$cleanVersion" `
  "/DAppNumericVersion=$numericVersion" `
  "/DSourceDir=$stageFull" `
  "/DOutputDir=$outputFull" `
  $issFull

if ($LASTEXITCODE -ne 0) {
  throw "Inno Setup compilation failed with exit code $LASTEXITCODE."
}

$setupName = "ExMind-v$cleanVersion-windows-x64-setup.exe"
$setupPath = Join-Path $outputFull $setupName
if (-not (Test-Path $setupPath)) {
  throw "Expected installer executable was not produced: $setupPath"
}

$setupInfo = Get-Item -LiteralPath $setupPath
if ($setupInfo.Length -lt 1MB) {
  throw "Produced installer is unexpectedly small ($($setupInfo.Length) bytes): $setupPath"
}

$sha256 = (Get-FileHash -LiteralPath $setupPath -Algorithm SHA256).Hash.ToLowerInvariant()
$shaFile = "$setupPath.sha256"
Set-Content -LiteralPath $shaFile -Value "$sha256  $setupName" -Encoding Ascii -NoNewline

Write-Host "[ExMind Installer] Built installer: $setupPath ($([Math]::Round($setupInfo.Length / 1MB, 2)) MB)"
Write-Host "[ExMind Installer] SHA-256: $sha256"
