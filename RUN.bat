@echo off
rem One-click launcher: prepares everything, then runs the project's track.py.
setlocal
title Dist-Tracker
rem Drop a module path inherited from PowerShell 7; it breaks Windows PowerShell.
set "PSModulePath="
if not exist "%~dp0launcher\setup.ps1" (
    echo Extract the whole ZIP to a folder first, then run RUN.bat from that folder.
    pause
    exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher\setup.ps1"
set "CODE=%ERRORLEVEL%"
echo.
if not "%CODE%"=="0" echo [FAILED] Exit code %CODE%. See the message above and the "logs" folder.
if not defined LAUNCHER_NO_PAUSE pause
exit /b %CODE%
