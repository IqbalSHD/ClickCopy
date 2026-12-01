@echo off
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-startup.ps1"
if errorlevel 1 (
    echo.
    echo Startup installation failed. Please review the error above.
    pause
    exit /b 1
)
echo.
pause
