@echo off
rem RecompLauncher's windowless setup step (recomplauncher.json "prepare"):
rem build the game from the player's disc with tools\setup.ps1.
rem   recomplauncher-setup.cmd <disc image> <runtime data directory>
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -Image "%~1" -Data "%~2"
exit /b %ERRORLEVEL%
