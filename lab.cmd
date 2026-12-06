@echo off
rem Keep the execution-policy override local to this launcher process.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lab.ps1" %*
exit /b %errorlevel%
