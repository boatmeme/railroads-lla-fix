@echo off
rem ===========================================================================
rem  Run-Patcher.bat
rem  One-click launcher for the Sid Meier's Railroads! 4 GB / LAA fix.
rem  Double-click this file. It will ask for Administrator permission
rem  (needed because the game lives in Program Files) and then run the patch.
rem  Keep this .bat in the same folder as Patch-Railroads.ps1.
rem ===========================================================================
setlocal

rem --- Re-launch as Administrator if we aren't already ---
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Asking Windows for Administrator permission...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

rem --- Run the patcher (PowerShell ships with every modern Windows) ---
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Patch-Railroads.ps1"

echo.
echo Press any key to close this window.
pause >nul
