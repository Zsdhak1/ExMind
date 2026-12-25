# 将外部 AetherUI-Flutter 的最新包同步到 ExMind/packages/ 供本地与 GitHub Actions 统一构建。
param(
  [string]$SourceRoot = 'G:\Projects\CodexProjects\Scompetition\AetherUI-Flutter\packages'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$dstRoot = Join-Path $repoRoot 'packages'
New-Item -ItemType Directory -Path $dstRoot -Force | Out-Null

foreach ($pkg in @('aether_ui', 'aether_window')) {
  $src = Join-Path $SourceRoot $pkg
  $dst = Join-Path $dstRoot $pkg
  if (-not (Test-Path $src)) {
    throw "未找到源目录：$src"
  }
  if (Test-Path $dst) {
    Remove-Item -LiteralPath $dst -Recurse -Force
  }
  robocopy $src $dst /E /XD build .dart_tool /XF *.iml /NFL /NDL /NJH /NJS /NC /NS | Out-Null
  if ($LASTEXITCODE -ge 8) {
    throw "同步 $pkg 失败（robocopy 退出码 $LASTEXITCODE）"
  }
  Write-Host "[sync_aui] Synced $pkg -> $dst"
}
