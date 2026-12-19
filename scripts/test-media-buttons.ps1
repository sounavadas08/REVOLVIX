param([Parameter(Mandatory=$true)][string]$Device)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$flutter = if (Test-Path '.tooling/flutter/bin/flutter.bat') { '.tooling/flutter/bin/flutter.bat' } else { 'flutter' }
$adb = if (Test-Path '.tooling/android-sdk/platform-tools/adb.exe') { '.tooling/android-sdk/platform-tools/adb.exe' } else { 'adb' }

function Invoke-MediaTestInput {
    & $adb -s $Device shell @args
    if ($LASTEXITCODE -ne 0) { throw 'Could not send test input to the selected Android device.' }
}

# Wait for the player to confirm each transition before sending the next key.
& $flutter test -d $Device integration_test/media_buttons_test.dart --dart-define=REVOLVIX_BUTTON_TEST=true -r expanded | ForEach-Object {
    Write-Output $_
    if ($_ -match 'SEND_BUTTON (\w+)') {
        switch ($matches[1]) {
            'headset' { Invoke-MediaTestInput input keyevent KEYCODE_HEADSETHOOK }
            'media' { Invoke-MediaTestInput input keyevent KEYCODE_MEDIA_PLAY_PAUSE }
            'background' {
                Invoke-MediaTestInput input keyevent KEYCODE_HOME
                Start-Sleep -Milliseconds 800
                Invoke-MediaTestInput cmd media_session dispatch headsethook
            }
            'resume' { Invoke-MediaTestInput cmd media_session dispatch headsethook }
            'toggle' { Invoke-MediaTestInput cmd media_session dispatch play-pause }
        }
    }
}
if ($LASTEXITCODE -ne 0) { throw 'Android headset test failed.' }
