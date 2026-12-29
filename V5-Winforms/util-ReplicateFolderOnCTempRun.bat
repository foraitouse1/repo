@echo off
setlocal

REM Path to the PowerShell script
set SCRIPT=%~dp0util-ReplicateFolderOnCTemp.ps1

REM Run the script
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"

echo.
pause