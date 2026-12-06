function Get-DunesFlutterCommand {
    $sdk = if ($env:DUNES_FLUTTER_SDK) { $env:DUNES_FLUTTER_SDK } else { 'D:\workspace\flutter_sdk_telos' }
    $command = Join-Path $sdk 'bin\flutter.bat'
    if (-not (Test-Path -LiteralPath $command)) {
        throw "Flutter SDK not found at $command. Set DUNES_FLUTTER_SDK to Flutter 3.47 or newer."
    }
    return $command
}
