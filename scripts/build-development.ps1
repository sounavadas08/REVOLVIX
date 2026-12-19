param([ValidateSet('android','windows')][string]$Platform = 'android', [switch]$PersonalSpotify)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
Set-Location $projectRoot
$config = @{}
Get-Content -LiteralPath (Join-Path $projectRoot '.env') | ForEach-Object {
  if ($_ -match '^(SUPABASE_URL|SUPABASE_PUBLISHABLE_KEY|SPOTIFY_CLIENT_ID)=(.*)$') { $config[$matches[1]] = $matches[2].Trim() }
}
foreach ($name in @('SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY')) {
  if (-not $config[$name]) { throw "Missing $name in the untracked .env file." }
}
$flutter = if (Test-Path '.tooling/flutter/bin/flutter.bat') { Join-Path $projectRoot '.tooling/flutter/bin/flutter.bat' } else { 'flutter' }
$defines = @(("--dart-define=SUPABASE_URL=" + $config['SUPABASE_URL']), ("--dart-define=SUPABASE_PUBLISHABLE_KEY=" + $config['SUPABASE_PUBLISHABLE_KEY']))
if ($PersonalSpotify) { $defines += '--dart-define=SPOTIFY_PERSONAL=true' }
if ($config['SPOTIFY_CLIENT_ID']) { $defines += "--dart-define=SPOTIFY_CLIENT_ID=$($config['SPOTIFY_CLIENT_ID'])" }
if ($Platform -eq 'android') { & $flutter build apk --debug @defines }
else { & $flutter build windows --release @defines }
if ($LASTEXITCODE -ne 0) { throw 'Flutter build failed.' }

if ($Platform -eq 'windows') {
  # CMake can keep a debug engine after switching build modes when engine timestamps match.
  $flutterBin = Split-Path (Get-Command $flutter).Source -Parent
  $releaseEngine = Join-Path $flutterBin 'cache/artifacts/engine/windows-x64-release/flutter_windows.dll'
  Copy-Item -LiteralPath $releaseEngine -Destination 'build/windows/x64/runner/Release/flutter_windows.dll' -Force
}
