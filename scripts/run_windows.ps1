Set-Location $PSScriptRoot\..

# 先关闭旧的 PC 端进程，避免编译链接时 dunes_app.exe 被占用
$oldProcs = Get-Process dunes_app -ErrorAction SilentlyContinue
if ($oldProcs) {
    Write-Host "Stopping existing dunes_app process(es)..."
    $oldProcs | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
}

# 导入 Visual Studio C++ 工具链环境变量（如果 cl.exe 不在 PATH 中）
if (-not (Get-Command cl.exe -ErrorAction SilentlyContinue)) {
    if (Test-Path 'D:\Microsoft\VC\Auxiliary\Build\vcvars64.bat') {
        cmd.exe /c "`"D:\Microsoft\VC\Auxiliary\Build\vcvars64.bat`" && set" | ForEach-Object {
            if ($_ -match '^([^=]+)=(.*)$') {
                Set-Item -Path "Env:$($matches[1])" -Value $matches[2]
            }
        }
    }
}

$env:PUB_CACHE = "D:\pubcache"
$env:CI = "true"
$env:FLUTTER_SUPPRESS_ANALYTICS = "true"

. .\scripts\resolve-dart-defines.ps1
. .\scripts\resolve-flutter.ps1
$flutterCommand = Get-DunesFlutterCommand
$d = Get-DunesDartDefines
Write-Host "Running flutter run -d windows --debug --no-pub with defines:"
$d | ForEach-Object { Write-Host "  $_" }
& $flutterCommand run -d windows --debug --no-pub @d
