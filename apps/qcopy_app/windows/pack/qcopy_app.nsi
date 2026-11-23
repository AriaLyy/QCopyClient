; QCopy Windows 安装包脚本（NSIS 3.x，Unicode）
;
; 先构建 release，再从 apps/qcopy_app 目录执行：
;   makensis -DAPP_VERSION=<x.y.z> windows\pack\qcopy_app.nsi
; 产物: build\windows\qcopy_app-<版本>-windows-setup.exe
;
; 口径：按用户安装（%LOCALAPPDATA%\Programs\QCopy），免 UAC；
; 开始菜单 + 桌面快捷方式，控制面板「应用」可见可卸载。

Unicode true

; 锚定到 apps/qcopy_app（本脚本在 windows/pack/ 下），任意 cwd 调用均成立
!cd "..\.."

!ifndef APP_VERSION
  !define APP_VERSION "0.0.0"
!endif
!define APP_NAME "QCopy"
!define APP_PUBLISHER "QCopy"
!define SRC_DIR "build\windows\x64\runner\Release"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\QCopy"

!include "MUI2.nsh"

; 安装器/卸载器 exe 图标 = 应用图标（替代 NSIS 默认图标）
!define MUI_ICON "windows\runner\resources\app_icon.ico"
!define MUI_UNICON "windows\runner\resources\app_icon.ico"

Name "${APP_NAME} ${APP_VERSION}"
OutFile "build\windows\qcopy_app-${APP_VERSION}-windows-setup.exe"
InstallDir "$LOCALAPPDATA\Programs\QCopy"
InstallDirRegKey HKCU "${UNINST_KEY}" "InstallLocation"
RequestExecutionLevel user
SetCompressor /SOLID lzma

VIProductVersion "${APP_VERSION}.0"
VIAddVersionKey /LANG=2052 "ProductName" "${APP_NAME}"
VIAddVersionKey /LANG=2052 "FileDescription" "${APP_NAME} 终端（局域网剪贴板同步与文件传输）"
VIAddVersionKey /LANG=2052 "FileVersion" "${APP_VERSION}.0"
VIAddVersionKey /LANG=2052 "ProductVersion" "${APP_VERSION}"
VIAddVersionKey /LANG=2052 "LegalCopyright" "仅限局域网分发"
VIAddVersionKey /LANG=2052 "Publisher" "${APP_PUBLISHER}"

!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\qcopy_app.exe"
!define MUI_FINISHPAGE_RUN_TEXT "安装完成后立即运行 ${APP_NAME}"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

Section "Install"
  SetOutPath "$INSTDIR"
  File /r "${SRC_DIR}\*.*"

  ; 快捷方式：开始菜单 + 桌面
  CreateDirectory "$SMPROGRAMS\${APP_NAME}"
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk" "$INSTDIR\qcopy_app.exe"
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\卸载 ${APP_NAME}.lnk" "$INSTDIR\Uninstall.exe"
  CreateShortcut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\qcopy_app.exe"

  ; 卸载信息（控制面板「应用」可见）
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP_NAME} ${APP_VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\qcopy_app.exe"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" "$INSTDIR\Uninstall.exe /S"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
SectionEnd

Section "Uninstall"
  RMDir /r "$INSTDIR"
  RMDir /r "$SMPROGRAMS\${APP_NAME}"
  Delete "$DESKTOP\${APP_NAME}.lnk"
  DeleteRegKey HKCU "${UNINST_KEY}"
SectionEnd
