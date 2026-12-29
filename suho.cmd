@echo off
setlocal
where node >nul 2>nul
if not errorlevel 1 goto :run_path
if exist "C:\nvm4w\nodejs\node.exe" goto :run_nvm
if exist "%ProgramFiles%\nodejs\node.exe" goto :run_pf
echo Node.js 22+ executable not found. 1>&2
exit /b 1
:run_path
node "%~dp0scripts\suho-cli.cjs" %*
exit /b %ERRORLEVEL%
:run_nvm
"C:\nvm4w\nodejs\node.exe" "%~dp0scripts\suho-cli.cjs" %*
exit /b %ERRORLEVEL%
:run_pf
"%ProgramFiles%\nodejs\node.exe" "%~dp0scripts\suho-cli.cjs" %*
exit /b %ERRORLEVEL%
