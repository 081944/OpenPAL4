# 构建 OpenPAL4 鸿蒙 HAP（前台运行，脚本结束即退出）
# hvigor 的 PackageHap 会 spawn java，必须原生设置 JAVA_HOME 指向 DevEco 自带 JBR。
# 本脚本不修改 build-profile.json5：签名由用户在 DevEco Studio 中完成。
# 用法：
#   build.ps1                 # debug 构建（DevEco 默认，-O0 -g）
#   build.ps1 -BuildMode release   # release 构建（CMake Release 优化，性能验证用）

param(
    [ValidateSet("debug", "release")]
    [string]$BuildMode = "debug"
)

$ErrorActionPreference = "Continue"
$DEVECO_HOME = @(
    $env:DEVECO_HOME,
    "C:\Program Files\Huawei\DevEco Studio",
    "D:\Program Files\Huawei\DevEco Studio"
) | Where-Object { $_ -and (Test-Path (Join-Path $_ "tools\hvigor\bin\hvigorw.bat")) } | Select-Object -First 1
if (-not $DEVECO_HOME) { Write-Host "ERROR: DevEco Studio not found" -ForegroundColor Red; exit 1 }

$env:DEVECO_HOME = $DEVECO_HOME
$env:DEVECO_SDK_HOME = "$DEVECO_HOME\sdk"
$env:JAVA_HOME = "$DEVECO_HOME\jbr"
$env:PATH = "$DEVECO_HOME\tools\node;$DEVECO_HOME\tools\hvigor\bin;$env:JAVA_HOME\bin;$env:PATH"

Set-Location $PSScriptRoot

& "$DEVECO_HOME\tools\hvigor\bin\hvigorw.bat" --stop-daemon 2>&1 | Out-Null

Write-Host "==> Building OpenPAL4 HarmonyOS HAP in $PSScriptRoot (buildMode=$BuildMode)"
& "$DEVECO_HOME\tools\hvigor\bin\hvigorw.bat" --mode module -p module=entry@default -p buildMode=$BuildMode assembleHap --watch false --analyze=normal 2>&1

$OUT_DIR = Join-Path $PSScriptRoot "entry\build\default\outputs\default"
$HAP = Join-Path $OUT_DIR "entry-default-signed.hap"
if (-not (Test-Path $HAP)) { $HAP = Join-Path $OUT_DIR "entry-default-unsigned.hap" }
if (Test-Path $HAP) {
    Write-Host "==> HAP ready: $HAP ($((Get-Item $HAP).Length) bytes)" -ForegroundColor Green
} else {
    Write-Host "ERROR: HAP not found in $OUT_DIR" -ForegroundColor Red
}

& "$DEVECO_HOME\tools\hvigor\bin\hvigorw.bat" --stop-daemon 2>&1 | Out-Null
