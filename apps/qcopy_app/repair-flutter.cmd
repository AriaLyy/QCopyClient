@echo off
rem repair-flutter.cmd - one-shot repair for D:\ohos\flutter toolchain.
rem Removes the broken (Linux) dart-sdk that lacks dart.exe, then lets
rem flutter.bat re-download the correct Windows dart-sdk.
setlocal
set "CACHE=D:\ohos\flutter\bin\cache"

if exist "%CACHE%\dart-sdk\bin\dart.exe" (
  echo dart-sdk already has dart.exe - nothing to repair.
  exit /b 0
)

echo [1/2] Removing broken dart-sdk ...
if exist "%CACHE%\dart-sdk" rmdir /s /q "%CACHE%\dart-sdk"
del "%CACHE%\dart-sdk.stamp" 2>nul
del "%CACHE%\engine-dart-sdk.stamp" 2>nul

echo [2/2] Re-downloading Windows dart-sdk via flutter.bat ...
call D:\ohos\flutter\bin\flutter.bat --version
if errorlevel 1 (
  echo repair FAILED - paste the output above to the assistant.
  exit /b 1
)

echo.
echo Repair done. Verify:  apps\qcopy_app\run-android.cmd
endlocal
