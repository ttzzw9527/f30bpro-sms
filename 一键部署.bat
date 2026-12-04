@echo off
setlocal
cd /d "%~dp0"
title F30B Pro SMS - one click deploy

set "PS=pwsh"
where pwsh >nul 2>nul
if errorlevel 1 set "PS=powershell"

set "ADB="
for %%p in ("%~dp0adb.exe" "%~dp0..\tools\adb.exe" "%~dp0..\..\tools\adb.exe") do (
  if exist "%%~fp" if not defined ADB set "ADB=%%~fp"
)

echo.
echo ==================================================
if defined ADB (
  echo   adb : %ADB%
  %PS% -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\deploy.ps1" %* -Adb "%ADB%"
) else (
  echo   adb : auto detect
  %PS% -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\deploy.ps1" %*
)
echo ==================================================
echo.
echo   Done. Open  http://192.168.0.1/esms.html
pause
