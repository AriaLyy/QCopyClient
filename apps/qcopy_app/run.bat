@echo off
rem QCopy unified client launcher (cmd wrapper) — see run.sh for details.
rem Usage: run.bat <windows|macos|android> [debug|release]
setlocal
set PLATFORM=%1
set MODE=%2
if "%MODE%"=="" set MODE=debug

if /i "%PLATFORM%"=="windows" (
  if /i "%MODE%"=="release" (
    flutter build windows --release
    start "" "build\windows\x64\runner\Release\qcopy_app.exe"
  ) else (
    flutter run -d windows
  )
  goto :eof
)

if /i "%PLATFORM%"=="android" (
  bash run.sh android %MODE%
  goto :eof
)

if /i "%PLATFORM%"=="macos" (
  echo macOS 目标需要在 macOS 主机上执行。
  goto :eof
)

echo 用法: run.bat ^<windows^|macos^|android^> [debug^|release]
exit /b 1
