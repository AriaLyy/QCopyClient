@echo off
rem run-android.cmd - cmd entry point; forwards to run-android.sh via Git Bash.
rem Usage: run-android [--release|--device <id>|--list|--dry-run]
rem NOTE: "where bash.exe" can resolve to the WSL launcher (System32\bash.exe),
rem which cannot run this script - prefer Git's bash and exclude System32.
setlocal EnableExtensions
set "SH=%~dp0run-android.sh"
set "BASH="
if exist "C:\Program Files\Git\bin\bash.exe" set "BASH=C:\Program Files\Git\bin\bash.exe"
if defined BASH goto run
if exist "%ProgramFiles%\Git\bin\bash.exe" set "BASH=%ProgramFiles%\Git\bin\bash.exe"
if defined BASH goto run
if exist "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" set "BASH=%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
if defined BASH goto run
for /f "delims=" %%I in ('where bash.exe 2^>nul ^| findstr /i /v "System32"') do if not defined BASH set "BASH=%%I"
if defined BASH goto run
echo Git Bash (bash.exe) not found. Install Git for Windows, or run in Git Bash:
echo   bash "%SH%" %*
exit /b 1

:run
"%BASH%" "%SH%" %*
endlocal
