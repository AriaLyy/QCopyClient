@echo off
rem package.cmd - Windows entry point; forwards to package.sh via Git Bash.
rem Usage: package.cmd [macos^|windows^|linux^|android^|all] [--aab] [--clean] [--out DIR]
rem NOTE: "where bash.exe" can resolve to the WSL launcher (System32\bash.exe
rem or the WindowsApps alias), which cannot run this script - prefer Git's
rem bash and exclude both.
setlocal EnableExtensions
set "SH=%~dp0package.sh"
set "BASH="
if exist "C:\Program Files\Git\bin\bash.exe" set "BASH=C:\Program Files\Git\bin\bash.exe"
if defined BASH goto run
if exist "%ProgramFiles%\Git\bin\bash.exe" set "BASH=%ProgramFiles%\Git\bin\bash.exe"
if defined BASH goto run
if exist "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" set "BASH=%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
if defined BASH goto run
for /f "delims=" %%I in ('where bash.exe 2^>nul ^| findstr /i /v "System32 WindowsApps"') do if not defined BASH set "BASH=%%I"
if defined BASH goto run
echo Git Bash (bash.exe) not found. Install Git for Windows, or run in Git Bash:
echo   bash "%SH%" %*
exit /b 1

:run
"%BASH%" "%SH%" %*
rem endlocal resets ERRORLEVEL - carry the code out via parse-time expansion.
set "RC=%ERRORLEVEL%"
endlocal & exit /b %RC%
