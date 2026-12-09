#!/usr/bin/env bash
# QCopy 客户端正式包打包(fastforge: Android APK / macOS DMG / Windows EXE / Linux DEB)。
#
# 用法:
#   ./package.sh [targets...] [选项]        # macOS / Linux / Git Bash
#   package.cmd [targets...] [选项]         # Windows cmd / PowerShell 转发入口
#
#   targets: macos | windows | linux | android | ios | all
#            省略 = 当前主机的桌面端; all = 当前主机桌面端 + ios(仅 macOS 宿主)+ android
#            (macOS/Windows/Linux 包只能在对应宿主上构建;iOS 需 macOS(Xcode);Android 不限宿主)
#
# 选项:
#   --aab           Android 额外产出上架用 .aab(默认只出 .apk)
#   --clean         fastforge 默认跳过 flutter clean;传本项则先 clean
#   --out <dir>     产物目录(默认 build/dist)
#   -h, --help      显示本帮助
#
# 产物(默认 build/dist,命名与 publish-macos.sh / TaiChi 版本库一致):
#   qcopy-macos-arm64-<ver>.dmg       fastforge dmg + 自签证书(装了才签)
#   qcopy-macos-x64-<ver>.dmg         同上(universal 裁剪出 Intel 单架构)
#   qcopy-windows-x64-<ver>-setup.exe fastforge exe(Inno Setup)+ signtool 签名
#   qcopy-linux-amd64-<ver>.deb       fastforge deb + debsigs 签名
#   qcopy-android-arm64-<ver>.apk     arm64-only APK,正式 keystore 签名
#   qcopy-ios-arm64-<ver>.ipa         未签名 ipa(flutter build ios --no-codesign,
#                                     真机安装需 AltStore/TrollStore 或自有证书重签)
#   版本取自 pubspec.yaml 的 version:(x.y.z+build),发布前先改 pubspec。
#   SHA256SUMS 必出;certs/linux/gnupg 存在时另出 SHA256SUMS.asc 与公钥。
#
# 依赖: flutter + fastforge(缺失时自动 dart pub global activate);
#       macOS 需 appdmg(npm i -g appdmg);Windows 需 Inno Setup 6.3+;
#       Linux 需 dpkg-deb(debsigs 可选,用于 deb 签名);iOS 需 macOS 主机 + Xcode。
set -euo pipefail

# 经 package.cmd 转发时 PATH 可能是裸 Windows PATH,coreutils 会解析到
# Windows 同名程序或直接找不到——先垫上 Git 的 /usr/bin(同 run.sh)。
export PATH="/usr/bin:/bin:$PATH"

cd "$(dirname "$0")"

usage() {
  sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

die() { echo "错误: $*" >&2; exit 1; }

# ---- 参数 ----

TARGETS=""
WANT_AAB=0
DO_CLEAN=0
OUT_DIR="build/dist"

while [ $# -gt 0 ]; do
  case "$1" in
    --aab)   WANT_AAB=1 ;;
    --clean) DO_CLEAN=1 ;;
    --out)
      [ $# -ge 2 ] || die "--out 缺参数"
      OUT_DIR="$2"; shift ;;
    -h|--help) usage 0 ;;
    macos|windows|linux|android|ios|all) TARGETS="$TARGETS $1" ;;
    *) echo "错误: 未知参数: $1" >&2; usage 1 ;;
  esac
  shift
done

# ---- 宿主 / 目标 ----

HOST="$(uname -s)"
case "$HOST" in
  Darwin)               HOST=macos ;;
  Linux)                HOST=linux ;;
  MINGW*|MSYS*|CYGWIN*) HOST=windows ;;
  *)                    HOST=unknown ;;
esac
[ "$HOST" != unknown ] || die "无法识别的宿主系统: $(uname -s)"

[ -n "${TARGETS// /}" ] || TARGETS="$HOST"
case " $TARGETS " in
  *" all "*)
    TARGETS="$HOST android"
    [ "$HOST" = macos ] && TARGETS="$HOST ios android"
    ;;
esac
DEDUP=""
for t in $TARGETS; do
  case " $DEDUP " in *" $t "*) continue ;; esac
  DEDUP="$DEDUP $t"
  if [ "$t" != android ]; then
    if [ "$t" = ios ]; then
      [ "$HOST" = macos ] || die "ios 包只能在 macOS 主机上构建(需 Xcode;当前宿主: $HOST);Android 包不限宿主。"
    elif [ "$t" != "$HOST" ]; then
      die "$t 包只能在 $t 主机上构建(当前宿主: $HOST);Android 包不限宿主。"
    fi
  fi
done
TARGETS="$DEDUP"

# ---- 版本 / 凭证 ----

version_line="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -1 | tr -d "'\"[:space:]")"
VERSION_NAME="${version_line%%+*}"
VERSION_CODE="${version_line#*+}"
[ "$VERSION_CODE" = "$version_line" ] && VERSION_CODE=""
[ -n "$VERSION_NAME" ] || die "无法从 pubspec.yaml 解析 version:"
case "$VERSION_NAME" in
  *[!A-Za-z0-9._-]*) die "版本号含非法字符: $VERSION_NAME" ;;
esac

# certs/ 整体 gitignore;credentials.env 由 certs/credentials.txt 同目录保存口令。
if [ -f certs/credentials.env ]; then
  set -a
  . ./certs/credentials.env
  set +a
fi
QCOPY_MACOS_IDENTITY="${QCOPY_MACOS_IDENTITY:-QCopy Self-Signed}"

# ---- 工具链 ----

FLUTTER_BIN="${FLUTTER:-}"
if [ -n "$FLUTTER_BIN" ]; then
  case "$FLUTTER_BIN" in
    */*) ;;
    *) FLUTTER_BIN="$(command -v "$FLUTTER_BIN" 2>/dev/null || echo "")" ;;
  esac
fi
if [ -z "$FLUTTER_BIN" ] && command -v flutter >/dev/null 2>&1; then
  FLUTTER_BIN="$(command -v flutter)"
fi
if [ -z "$FLUTTER_BIN" ] && [ -x "$HOME/fvm/default/bin/flutter" ]; then
  FLUTTER_BIN="$HOME/fvm/default/bin/flutter"
fi
[ -n "$FLUTTER_BIN" ] || die "未找到 flutter——设置 FLUTTER=/path/to/flutter 或把 flutter 加入 PATH。"
# fastforge 通过 PATH 找 flutter/dart
FLUTTER_DIR="$(dirname "$FLUTTER_BIN")"
[ "$FLUTTER_DIR" = "." ] || export PATH="$FLUTTER_DIR:$PATH"
DART_BIN="$FLUTTER_DIR/dart"
[ -x "$DART_BIN" ] || DART_BIN="dart"

pub_cache_bin() {
  case "$HOST" in
    windows) echo "${LOCALAPPDATA:-$HOME/AppData/Local}/Pub/Cache/bin" ;;
    *)       echo "$HOME/.pub-cache/bin" ;;
  esac
}

FASTFORGE_BIN="${FASTFORGE:-}"
if [ -z "$FASTFORGE_BIN" ] && command -v fastforge >/dev/null 2>&1; then
  FASTFORGE_BIN="$(command -v fastforge)"
fi
if [ -z "$FASTFORGE_BIN" ]; then
  PB="$(pub_cache_bin)"
  if [ -x "$PB/fastforge" ]; then FASTFORGE_BIN="$PB/fastforge"
  elif [ -f "$PB/fastforge.bat" ]; then FASTFORGE_BIN="$PB/fastforge.bat"; fi
fi
if [ -z "$FASTFORGE_BIN" ]; then
  echo ">> 未找到 fastforge,安装 0.6.14(dart pub global activate)..."
  "$DART_BIN" pub global activate fastforge 0.6.14
  PB="$(pub_cache_bin)"
  if [ -x "$PB/fastforge" ]; then FASTFORGE_BIN="$PB/fastforge"
  elif [ -f "$PB/fastforge.bat" ]; then FASTFORGE_BIN="$PB/fastforge.bat"; fi
fi
[ -n "$FASTFORGE_BIN" ] || die "fastforge 安装失败——手动执行: dart pub global activate fastforge 0.6.14"

ff() {
  case "$FASTFORGE_BIN" in
    *.bat|*.cmd) cmd //c "$(cygpath -w "$FASTFORGE_BIN")" "$@" ;;
    *) "$FASTFORGE_BIN" "$@" ;;
  esac
}

desktop_arch() {
  case "$HOST" in
    macos)   [ "$(uname -m)" = arm64 ] && echo arm64 || echo x64 ;;
    linux)   [ "$(uname -m)" = aarch64 ] && echo arm64 || echo x64 ;;
    windows) [ "${PROCESSOR_ARCHITECTURE:-AMD64}" = ARM64 ] && echo arm64 || echo x64 ;;
  esac
}

# ---- 钥匙串恢复 ----

ORIG_KC=()
KC_ADDED=0
restore_keychains() {
  if [ "$KC_ADDED" = 1 ]; then
    security list-keychains -d user -s ${ORIG_KC[@]+"${ORIG_KC[@]}"} || true
    KC_ADDED=0
  fi
}
trap restore_keychains EXIT

mkdir -p "$OUT_DIR"
# 绝对化:tar 等工具切目录后相对路径会落错地方。
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
FF_OUT="build/fastforge-dist"
# appdmg/Inno 不覆盖同名产物;本轮构建从干净的 fastforge 目录开始。
rm -rf "$FF_OUT"
# 同时清掉上一轮的正式包,防止旧命名(universal/android 全量)混进本轮发布。
rm -f "$OUT_DIR"/qcopy-*

ARTIFACTS=""
record() { ARTIFACTS="$ARTIFACTS$1
"; }

echo "=== QCopy 正式包: ${VERSION_NAME}${VERSION_CODE:+ ($VERSION_CODE)} ==="
echo "宿主: $HOST   目标:${TARGETS}"
echo "flutter: $FLUTTER_BIN"
echo "fastforge: $FASTFORGE_BIN"
echo

"$FLUTTER_BIN" pub get

# ---- fastforge 调用 ----

ff_package() { # <platform> <targets> [额外参数...]
  local platform="$1" targets="$2"; shift 2
  local args=(package --platform "$platform" --targets "$targets")
  [ "$DO_CLEAN" = 1 ] || args+=(--skip-clean)
  ff "${args[@]}" "$@"
}

ff_latest() { # <文件名后缀> —— 取本轮最新产物
  ls -t "$FF_OUT"/*/*"$1" 2>/dev/null | head -1 || true
}

# ---- macOS:fastforge dmg + 自签身份 ----

MAC_KC=""

mac_signing_prepare() {
  local kc="$PWD/certs/macos/qcopy-codesign.keychain-db"
  local line
  [ -f "$kc" ] || return 0
  [ -n "${MACOS_KEYCHAIN_PASSWORD:-}" ] ||
    { echo "!! 缺 MACOS_KEYCHAIN_PASSWORD,保持 ad-hoc 签名" >&2; return 0; }
  security unlock-keychain -p "$MACOS_KEYCHAIN_PASSWORD" "$kc" ||
    { echo "!! 自签钥匙串解锁失败,保持 ad-hoc 签名" >&2; return 0; }
  ORIG_KC=()
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%\"}"; line="${line#\"}"
    [ -n "$line" ] && ORIG_KC+=("$line")
  done <<EOF
$(security list-keychains -d user)
EOF
  security list-keychains -d user -s ${ORIG_KC[@]+"${ORIG_KC[@]}"} "$kc"
  KC_ADDED=1
  MAC_KC="$kc"
}

build_macos() {
  local arch src out
  command -v appdmg >/dev/null 2>&1 ||
    die "macOS dmg 依赖 appdmg——先执行: npm i -g appdmg"
  mac_signing_prepare
  # Flutter 的 macOS release 默认输出 universal(x86_64+arm64,已 lipo 实证),
  # Intel 版无需交叉编译:hook 里用 ditto --arch 裁出单架构再重签。
  local snap="$PWD/build/macos/qcopy-universal.app"
  rm -rf "$snap"
  for arch in arm64 x64; do
    echo ">> macOS dmg (fastforge, $arch)"
    ff_package macos dmg \
      --hook-pre "QCOPY_THIN_ARCH=$arch QCOPY_UNIVERSAL_SNAPSHOT='$snap' sh '$PWD/tool/sign-macos-app.sh'"
    src="$(ff_latest .dmg)"
    [ -n "$src" ] || die "fastforge 未产出 .dmg(看上方 fastforge 输出)"
    if [ -n "$MAC_KC" ] &&
       security find-identity -v -p codesigning "$MAC_KC" 2>/dev/null |
         grep -q "$QCOPY_MACOS_IDENTITY"; then
      if codesign --force --sign "$QCOPY_MACOS_IDENTITY" "$src"; then
        echo ">> DMG 已签名($QCOPY_MACOS_IDENTITY,自签)"
      else
        echo "!! DMG 签名失败,产物保留未签名" >&2
      fi
    fi
    out="$OUT_DIR/qcopy-macos-$arch-$VERSION_NAME.dmg"
    cp "$src" "$out"; record "$out"
    rm -f "$src"   # 两次同名产物,清掉避免 appdmg "Target already exists"
  done
  rm -rf "$snap"
}

# ---- iOS:未签名 ipa(flutter build ios --no-codesign) ----

# 不走 fastforge:flutter build ipa 的导出阶段强制代码签名,无 Apple 证书时必败;
# 未签名路径直接 --no-codesign 构建后手工压 Payload。产物不可直接对外分发,
# 真机安装需 AltStore/TrollStore 侧载或自有证书重签(要正式签名时再加 Secrets 材料)。
build_ios() {
  local src out tmp
  echo ">> iOS ipa (flutter build ios, 未签名)"
  "$FLUTTER_BIN" build ios --release --no-codesign
  src="build/ios/iphoneos/Runner.app"
  [ -d "$src" ] || die "未产出 Runner.app(看上方 flutter 输出)"
  tmp="$FF_OUT/ios-ipa"
  rm -rf "$tmp"
  mkdir -p "$tmp/Payload"
  cp -R "$src" "$tmp/Payload/"
  out="$OUT_DIR/qcopy-ios-arm64-$VERSION_NAME.ipa"
  (cd "$tmp" && zip -qry "$out" Payload)
  rm -rf "$tmp"
  record "$out"
}

# ---- Windows:fastforge exe(Inno Setup)+ signtool ----

find_iscc() {
  local p
  if [ -n "${INNO_SETUP_PATH:-}" ] && [ -x "$INNO_SETUP_PATH/ISCC.exe" ]; then
    echo "$INNO_SETUP_PATH/ISCC.exe"; return 0
  fi
  if command -v iscc >/dev/null 2>&1; then command -v iscc; return 0; fi
  p="/c/Program Files (x86)/Inno Setup 6/ISCC.exe"
  [ -x "$p" ] && { echo "$p"; return 0; }
  return 1
}

find_signtool() {
  local p
  if command -v signtool >/dev/null 2>&1; then command -v signtool; return 0; fi
  p="$(ls -d "/c/Program Files (x86)/Windows Kits/10/bin"/*/x64/signtool.exe 2>/dev/null |
       sort -V | tail -1 || true)"
  [ -n "$p" ] || p="$(ls -d "/c/Program Files (x86)/Windows Kits/10/bin"/*/x86/signtool.exe 2>/dev/null |
       sort -V | tail -1 || true)"
  [ -n "$p" ] && { echo "$p"; return 0; }
  return 1
}

sign_windows_exe() {
  local exe="$1" pfx="certs/windows/qcopy-codesign.pfx" st
  [ -f "$pfx" ] || { echo "!! 未找到 $pfx,安装包未签名" >&2; return 0; }
  [ -n "${WINDOWS_PFX_PASSWORD:-}" ] ||
    { echo "!! 缺 WINDOWS_PFX_PASSWORD,安装包未签名" >&2; return 0; }
  st="$(find_signtool)" ||
    { echo "!! 未找到 signtool(Windows SDK),安装包未签名" >&2; return 0; }
  # Git Bash(MSYS)会把 /fd /f /p 这类以 / 开头的参数改写成 C:/Program Files/Git/fd、
  # F:/、P:/ 再传给原生 signtool,表现为「No file digest algorithm specified」
  # (2026-12-08 run #12 实录);MSYS2_ARG_CONV_EXCL='*' 让参数原样透传——文件参数
  # 本就由 cygpath -w 转成了 Windows 路径,不依赖这层自动转换。
  if MSYS2_ARG_CONV_EXCL='*' "$st" sign /fd SHA256 /f "$(cygpath -w "$pfx")" \
       /p "$WINDOWS_PFX_PASSWORD" "$(cygpath -w "$exe")" >/dev/null; then
    echo ">> EXE 已签名(自签证书,SmartScreen 仍会提示未知发布者)"
  else
    echo "!! EXE 签名失败,产物保留未签名" >&2
  fi
}

build_windows() {
  local arch src out
  find_iscc >/dev/null || die "Windows exe 依赖 Inno Setup 6.3+——https://jrsoftware.org/isdl.php"
  arch="$(desktop_arch)"
  echo ">> Windows exe (fastforge, $arch)"
  ff_package windows exe
  src="$(ff_latest -setup.exe)"
  [ -n "$src" ] || die "fastforge 未产出 setup.exe(看上方 fastforge 输出)"
  sign_windows_exe "$src"
  out="$OUT_DIR/qcopy-windows-$arch-$VERSION_NAME-setup.exe"
  cp "$src" "$out"; record "$out"
}

# ---- Linux:fastforge deb + debsigs ----

sign_linux_deb() {
  local deb="$1" gnupg="$PWD/certs/linux/gnupg" fpr
  [ -d "$gnupg" ] || { echo "!! 未找到 Linux GPG 密钥,deb 未签名" >&2; return 0; }
  if ! command -v debsigs >/dev/null 2>&1; then
    echo "!! 未安装 debsigs,deb 未签名(apt install debsigs 后可补签)" >&2
    return 0
  fi
  fpr="${GPG_FPR:-$(GNUPGHOME="$gnupg" gpg --with-colons --list-secret-keys 2>/dev/null |
        awk -F: '/^fpr:/{print $10;exit}' || true)}"
  if GNUPGHOME="$gnupg" debsigs --sign=origin --default-key "$fpr" "$deb"; then
    echo ">> deb 已签名(GPG: $fpr)"
  else
    echo "!! deb 签名失败,产物保留未签名" >&2
  fi
}

build_linux() {
  local arch src out
  command -v dpkg-deb >/dev/null 2>&1 ||
    die "Linux deb 需要 dpkg-deb——Debian/Ubuntu: apt install dpkg-dev"
  [ -d linux ] || die "缺 linux/ 平台目录——先执行: flutter create --platforms=linux ."
  arch="$(desktop_arch)"
  echo ">> Linux deb (fastforge, $arch)"
  ff_package linux deb
  src="$(ff_latest .deb)"
  [ -n "$src" ] || die "fastforge 未产出 .deb(看上方 fastforge 输出)"
  sign_linux_deb "$src"
  out="$OUT_DIR/qcopy-linux-$([ "$arch" = arm64 ] && echo arm64 || echo amd64)-$VERSION_NAME.deb"
  cp "$src" "$out"; record "$out"
}

# ---- Android:fastforge apk/aab + 正式 keystore ----

java_major() {
  "$1" -version 2>&1 | sed -n 's/.*version "\([0-9][0-9]*\).*/\1/p' | head -1
}

to_native_path() {
  if [ "$HOST" = windows ] && command -v cygpath >/dev/null 2>&1; then
    cygpath -w "$1"
  else
    echo "$1"
  fi
}

detect_jdk() {
  local c v x cands
  cands=("")
  [ -n "${JAVA_HOME:-}" ] && cands+=("$JAVA_HOME")
  case "$HOST" in
    macos)
      # 优先真实 JDK 安装;/usr/bin/java 只是系统桩(取家目录会得到 /usr)。
      for x in 21 17; do
        c="$(/usr/libexec/java_home -v "$x" 2>/dev/null || true)"
        [ -n "$c" ] && cands+=("$c")
      done ;;
    windows)
      cands+=("/d/scoop/user/apps/temurin21-jdk/current"
              "/d/scoop/user/apps/temurin17-jdk/current"
              "/c/Program Files/Android/Android Studio/jbr") ;;
    linux)
      for x in /usr/lib/jvm/*21* /usr/lib/jvm/*17*; do
        [ -e "$x" ] && cands+=("$x")
      done ;;
  esac
  command -v java >/dev/null 2>&1 &&
    cands+=("$(dirname "$(dirname "$(command -v java)")")")
  for c in ${cands[@]+"${cands[@]}"}; do
    [ -n "$c" ] && [ "$c" != /usr ] || continue
    case "$c" in *\\*) c="$(cygpath -u "$c" 2>/dev/null || echo "$c")" ;; esac
    if [ -x "$c/bin/java" ]; then v="$(java_major "$c/bin/java")"
    elif [ -x "$c/bin/java.exe" ]; then v="$(java_major "$c/bin/java.exe")"
    else continue; fi
    case "$v" in
      17|18|19|20|21) echo "$c"; return 0 ;;
    esac
  done
  return 1
}

apksigner_bin() {
  local sdk
  for sdk in "$(sed -n 's/^sdk\.dir=//p' android/local.properties 2>/dev/null)" \
             "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" \
             "$HOME/Library/Android/sdk" "/Users/Shared/android/android-sdk-as"; do
    [ -n "$sdk" ] && [ -d "$sdk/build-tools" ] || continue
    ls "$sdk"/build-tools/*/apksigner 2>/dev/null | sort -n | tail -1
    return 0
  done
  return 1
}

build_android() {
  local jdk targets src out
  jdk="$(detect_jdk)" || die "未找到 JDK 17~21——Gradle 拒绝 Java 25。设置 JAVA_HOME 后重试。"
  if [ ! -f android/key.properties ]; then
    echo "!! 未配置 android/key.properties,APK 回退 debug 签名(不能对外正式分发)。" >&2
  fi
  echo ">> Android apk arm64 (fastforge, JDK: $jdk)"
  JAVA_HOME="$(to_native_path "$jdk")" PATH="$jdk/bin:$PATH" \
    ff_package android apk --build-target-platform android-arm64
  src="$(ff_latest .apk)"
  [ -n "$src" ] || die "fastforge 未产出 .apk(看上方 fastforge 输出)"
  out="$OUT_DIR/qcopy-android-arm64-$VERSION_NAME.apk"
  cp "$src" "$out"; record "$out"
  local apksigner
  apksigner="$(apksigner_bin || true)"
  if [ -n "$apksigner" ]; then
    "$apksigner" verify --print-certs "$out" 2>/dev/null |
      sed -n 's/^Signer #1 certificate SHA-256 digest: />> APK 签名 SHA256: /p' | head -1 || true
  fi

  if [ "$WANT_AAB" = 1 ]; then
    src="$(ff_latest .aab)"
    [ -n "$src" ] || die "fastforge 未产出 .aab"
    out="$OUT_DIR/qcopy-android-$VERSION_NAME.aab"
    cp "$src" "$out"; record "$out"
  fi
}

# ---- 执行 ----

for t in $TARGETS; do
  case "$t" in
    macos)   build_macos ;;
    ios)     build_ios ;;
    windows) build_windows ;;
    linux)   build_linux ;;
    android) build_android ;;
  esac
done

# ---- 校验和 / GPG / 汇总 ----

SUM_FILE="$OUT_DIR/SHA256SUMS"
: > "$SUM_FILE"
echo
echo "=== 完成: $OUT_DIR ==="
printf '%s' "$ARTIFACTS" | while IFS= read -r f; do
  [ -n "$f" ] || continue
  if command -v shasum >/dev/null 2>&1; then
    h="$(shasum -a 256 "$f" | awk '{print $1}')"
  else
    h="$(sha256sum "$f" | awk '{print $1}')"
  fi
  printf '%s  %s\n' "$h" "$(basename "$f")" >> "$SUM_FILE"
  echo "  $(basename "$f")  ($(du -h "$f" | cut -f1))"
done
echo "  SHA256SUMS"

if [ -d certs/linux/gnupg ]; then
  if GNUPGHOME="$PWD/certs/linux/gnupg" gpg --batch --yes --armor \
       --detach-sign -o "$SUM_FILE.asc" "$SUM_FILE" 2>/dev/null; then
    cp certs/linux/qcopy-release-public.asc "$OUT_DIR/qcopy-signing-key.asc"
    echo "  SHA256SUMS.asc / qcopy-signing-key.asc"
  fi
fi

case "$TARGETS" in
  *macos*)
    echo
    echo "发布到 OSS/版本库: ./publish.sh $OUT_DIR"
    ;;
esac
