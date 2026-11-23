#!/usr/bin/env bash
# QCopy unified client launcher (T-107 follow-up).
#
# Usage:
#   ./run.sh <platform> [mode]   (Git Bash)
#   run.cmd <platform> [mode]    (cmd / PowerShell - forwards to this script)
#
#   platform: windows | macos | android
#   mode:     debug (default) | release | pack (windows 出安装包)
#
# Examples:
#   ./run.sh windows              # run desktop with hot reload (flutter run)
#   ./run.sh windows release      # build release exe and launch it
#   ./run.sh windows pack         # build release + NSIS 安装包（免 UAC，带卸载）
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
  debug|release|pack) ;;
  *) echo "未知模式: $MODE(可选 debug | release | pack)"; exit 1 ;;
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

# 同一台手机会同时挂 mDNS 名式和 IP:port 式两个句柄，不带 -s 的 adb 直接
# "more than one device"。取句柄规则与 run-android.sh 一致：优先用 mDNS 广播
# 重连出来的新鲜 IP:port（名式句柄含空格，解析 adb devices 容易切错）。
adb_serial() {
  local t n ip
  for t in $(adb mdns services 2>/dev/null | awk -F'\t' '/_adb-tls-connect\._tcp/ {print $NF}'); do
    if adb connect "$t" >/dev/null 2>&1 &&
       [[ "$(adb -s "$t" get-state 2>/dev/null | tr -d '\r')" == "device" ]]; then
      echo "$t"
      return 0
    fi
  done
  # 广播过期时（手机换过端口、mDNS 已静默）adb 里往往还挂着上一次 connect 的
  # IP:port 句柄，它比名式句柄新鲜；名式句柄含空格，解析 adb devices 容易切错。
  ip=$(adb devices | tr -d '\r' | grep $'\tdevice$' | sed $'s/\t.*//' |
    grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]+$' | head -1)
  if [[ -n "$ip" ]] &&
     [[ "$(adb -s "$ip" get-state 2>/dev/null | tr -d '\r')" == "device" ]]; then
    echo "$ip"
    return 0
  fi
  n=$(adb devices | tr -d '\r' | grep -c $'\tdevice$' || true)
  (( n > 0 )) || { echo "没有在线的 Android 设备（adb devices 确认授权/无线调试）。" >&2; return 1; }
  (( n == 1 )) || { echo "多个设备且无无线句柄——用 ANDROID_SERIAL=<id> 指定，或只保留一台连接。" >&2; return 1; }
  adb devices | tr -d '\r' | grep $'\tdevice$' | sed $'s/\t.*//'
}

launch_android() {
  local jdk apk serial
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
  # android/build.gradle 把 rootProject.buildDir 设成 "../build"，产物落在
  # app 根的 build/ 下（相对当前目录即正确路径），不要再加 android/ 前缀。
  serial=$(adb_serial) || exit 1

  echo ">> 安装 $apk 到 $serial"
  adb -s "$serial" install -r "$apk"

  echo ">> 启动 dev.qcopy.qcopy_app"
  adb -s "$serial" shell am start -n "dev.qcopy.qcopy_app/.MainActivity"
}

case "$PLATFORM" in
  windows)
    if [[ "$MODE" == "release" ]]; then
      flutter build windows --release
      echo ">> 启动 build/windows/x64/runner/Release/qcopy_app.exe"
      start "" "build/windows/x64/runner/Release/qcopy_app.exe"
    elif [[ "$MODE" == "pack" ]]; then
      # 出安装包：release 构建 + NSIS 打包（脚本 windows/pack/qcopy_app.nsi）。
      # 依赖 scoop 的 nsis（makensis shim 在 PATH）；按用户安装免 UAC。
      flutter build windows --release
      version=$(sed -n 's/^version: \([0-9.]*\).*/\1/p' pubspec.yaml)
      makensis -DAPP_VERSION="${version}" windows/pack/qcopy_app.nsi
      echo ">> 产物: build/windows/qcopy_app-${version}-windows-setup.exe"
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
