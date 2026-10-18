#!/usr/bin/env bash
# QCopy unified client launcher (T-107 follow-up).
#
# Usage:
#   ./run.sh <platform> [mode]   (Git Bash)
#   run.cmd <platform> [mode]    (cmd / PowerShell - forwards to this script)
#
#   platform: windows | macos | android
#   mode:     debug (default) | release
#
# Examples:
#   ./run.sh windows              # run desktop with hot reload (flutter run)
#   ./run.sh windows release      # build release exe and launch it
#   ./run.sh android              # build debug apk, install, launch on device
#   ./run.sh android release      # build release apk, install, launch
#   ./run.sh macos                # (macOS host only)
#   ./run.sh macos release        # build release .app and pack a .dmg
set -euo pipefail

# Via run.cmd, bash inherits a bare Windows PATH without Git's /usr/bin -
# coreutils (sed/head/ls) used here and inside the flutter wrapper would
# resolve to nothing or Windows namesakes.
export PATH="/usr/bin:/bin:$PATH"

cd "$(dirname "$0")"

PLATFORM="${1:-}"
MODE="${2:-debug}"

if [[ -z "$PLATFORM" ]]; then
  sed -n '2,14p' "$0"
  exit 1
fi

case "$MODE" in
  debug|release) ;;
  *) echo "未知模式: $MODE(可选 debug | release)"; exit 1 ;;
esac

# ---------------------------------------------------------------------------
# Android: Gradle needs JDK 17~21 (Java 25 is rejected). Auto-detect a
# compatible JDK, then build with gradlew directly (flutter build would use
# Android Studio's JBR, which may be too new), install via adb, and launch.
# ---------------------------------------------------------------------------
detect_jdk() {
  local candidates=(
    "${JAVA_HOME:-}"
    "/d/scoop/user/apps/temurin21-jdk/current"
    "/d/scoop/user/apps/temurin17-jdk/current"
    "/c/Program Files/Android/Android Studio/jbr"
  )
  local c v
  for c in "${candidates[@]}"; do
    [[ -n "$c" && -x "$c/bin/java.exe" ]] || continue
    v=$("$c/bin/java.exe" -version 2>&1 | head -1)
    case "$v" in
      *'"'17*|*'"'21*) echo "$c"; return 0 ;;
    esac
  done
  return 1
}

launch_android() {
  local jdk apk
  jdk=$(detect_jdk) || {
    echo "未找到 JDK 17/21——apk 构建需要(Java 25 会被 Gradle 拒绝)。"
    echo "请设置 JAVA_HOME 后重试。"
    exit 1
  }
  echo ">> Android 构建(JDK: $jdk,mode: $MODE)"

  if [[ "$MODE" == "release" ]]; then
    (cd android && ./gradlew assembleRelease "-Dorg.gradle.java.home=$jdk")
    apk="build/app/outputs/apk/release/app-release.apk"
  else
    (cd android && ./gradlew assembleDebug "-Dorg.gradle.java.home=$jdk")
    apk="build/app/outputs/apk/debug/app-debug.apk"
  fi
  # gradlew runs inside android/ — normalize the artifact path.
  apk="android/${apk#android/}"

  echo ">> 安装 $apk"
  adb install -r "$apk"

  echo ">> 启动 dev.qcopy.qcopy_app"
  adb shell am start -n "dev.qcopy.qcopy_app/.MainActivity"
}

case "$PLATFORM" in
  windows)
    if [[ "$MODE" == "release" ]]; then
      flutter build windows --release
      echo ">> 启动 build/windows/x64/runner/Release/qcopy_app.exe"
      start "" "build/windows/x64/runner/Release/qcopy_app.exe"
    else
      flutter run -d windows
    fi
    ;;

  macos)
    if [[ "$OSTYPE" != darwin* ]]; then
      echo "macOS 目标需要在 macOS 主机上执行。"; exit 1
    fi
    if [[ "$MODE" == "release" ]]; then
      flutter build macos --release
      # 产品名来自 macos/Runner/Configs/AppInfo.xcconfig（qcopy_desktop），
      # 用 glob 取实际产物，避免改名后脚本失效。
      app=$(ls -d build/macos/Build/Products/Release/*.app | head -1)
      # 打包 drag-to-install dmg（无开发者证书，不做公证；仅本机/内网分发）。
      version=$(sed -n 's/^version: \([0-9.]*\).*/\1/p' pubspec.yaml)
      dist="build/macos/dist"
      rm -rf "$dist"
      mkdir -p "$dist/QCopy"
      cp -R "$app" "$dist/QCopy/"
      ln -s /Applications "$dist/QCopy/Applications"
      hdiutil create -volname "QCopy" -srcfolder "$dist" -ov -format UDZO \
        "build/macos/qcopy_app-${version}-macos.dmg" >/dev/null
      rm -rf "$dist"
      echo ">> 产物: build/macos/qcopy_app-${version}-macos.dmg"
      open "$app"
    else
      flutter run -d macos
    fi
    ;;

  android)
    launch_android
    ;;

  *)
    echo "未知平台: $PLATFORM(windows | macos | android)"
    exit 1
    ;;
esac
