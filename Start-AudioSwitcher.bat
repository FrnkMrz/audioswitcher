@echo off
set "SCRIPT_DIR=%~dp0"
start "" powershell.exe -STA -WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%AudioSwitcher.ps1" %*
