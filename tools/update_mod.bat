@echo off
rem Installs the newest SpeedrunBot from GitHub and keeps a copy of the last Lua.log.
rem Everything below the marker line is run by PowerShell.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t = [IO.File]::ReadAllText('%~f0'); Invoke-Expression $t.Substring($t.LastIndexOf('#PS#') + 4)"
if errorlevel 1 (echo. & echo Not updated.) else (echo. & echo Update complete.)
pause
exit /b
#PS#
$ErrorActionPreference = 'Stop'
$tmp = Join-Path $env:TEMP 'SpeedrunBotUpdate'
try {
  if (Get-Process -Name 'CivilizationVI*' -ErrorAction SilentlyContinue) {
    Write-Host 'Civilization VI is running. Go to its main menu first (leave the current match).'
    if ((Read-Host 'At the main menu now? Press Enter to update, or type n to cancel') -eq 'n') { Write-Host 'Cancelled. Nothing was changed.'; exit 1 }
    $running = $true
  }
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $ProgressPreference = 'SilentlyContinue'
  $docs = [Environment]::GetFolderPath('MyDocuments')
  $mods = Join-Path $docs 'My Games\Sid Meier''s Civilization VI\Mods'
  if (-not (Test-Path -LiteralPath $mods)) { Write-Host ('Mods folder not found: ' + $mods); exit 1 }
  $log = Join-Path $env:LOCALAPPDATA 'Firaxis Games\Sid Meier''s Civilization VI\Logs\Lua.log'
  if (Test-Path -LiteralPath $log) {
    $keep = Join-Path $docs 'SpeedrunBot_logs'
    try {
    New-Item -ItemType Directory -Force -Path $keep | Out-Null
    $name = 'Lua_' + (Get-Item -LiteralPath $log).LastWriteTime.ToString('yyyyMMdd_HHmmss') + '.log'
    Copy-Item -LiteralPath $log -Destination (Join-Path $keep $name) -Force
    Write-Host ('Log saved: ' + (Join-Path $keep $name))
    } catch { Write-Host ('Log not saved: ' + $_.Exception.Message) }
  }
  if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
  New-Item -ItemType Directory -Path $tmp | Out-Null
  $zip = Join-Path $tmp 'mod.zip'
  Invoke-WebRequest -UseBasicParsing -Uri 'https://codeload.github.com/lywjkl2-rgb/vic666spdr/zip/refs/heads/claude/nice-ritchie-ujxt87' -OutFile $zip
  Expand-Archive -LiteralPath $zip -DestinationPath $tmp
  $info = Get-ChildItem -LiteralPath $tmp -Recurse -Filter 'SpeedrunBot.modinfo' | Select-Object -First 1
  if (-not $info) { throw 'SpeedrunBot.modinfo is missing from the download' }
  $target = Join-Path $mods 'SpeedrunBot'
  if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
  Copy-Item -LiteralPath $info.DirectoryName -Destination $target -Recurse
  $version = ([xml](Get-Content -LiteralPath (Join-Path $target 'SpeedrunBot.modinfo') -Raw)).Mod.version
  Write-Host ('SpeedrunBot v' + $version + ' installed: ' + $target)
  if ($running) { Write-Host ('Load a save or start a new match. If the screen does not show v' + $version + ', restart the game.') }
} catch {
  Write-Host ('FAILED: ' + $_.Exception.Message)
  exit 1
} finally {
  if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
