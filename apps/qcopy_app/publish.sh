#!/usr/bin/env bash
# QCopy 客户端正式包上传七牛 OSS + TaiChi 版本落库
# (依据《Taichi 应用版本推送与查询 API 使用手册》,流程对齐 LnZip 的 oss/register 任务)。
#
# 用法:
#   ./publish.sh [产物或目录...] [选项]
#   省略产物 = build/dist 下全部 qcopy-* 正式包;传目录则扫该目录。
#
# 选项:
#   --only <macos|windows|linux|android|ios>  只发布指定平台
#   --arch <arch>                         覆盖落库 arch(仅单产物时推荐)
#   --app-id <id>                         覆盖 PORTAL_APP_ID
#   --api <base>                          覆盖 REG_API_BASE(落库 API 基址)
#   --skip-upload                         只落库(对象已在 OSS)
#   --skip-register                       只上传不落库
#   --dry-run                             只打印计划
#   -h, --help
#
# 凭证:
#   OSS_AK / OSS_SK                      七牛 AK/SK;缺省读仓库根 oss.txt
#                                        (AK:... / SK:... 两行)
#   REG_API_BASE                         TaiChi 落库 API 基址(刻意不入库不公开;
#                                        也可写进 oss.txt 的 REG_API_BASE: 行)
#   PORTAL_APP_ID / PORTAL_APP_SECRET    TaiChi「应用管理」的应用 ID/密钥
#                                        (落库与门户推送同一套;也可写进 oss.txt
#                                        的 PORTAL_APP_ID:/PORTAL_APP_SECRET: 行)
#   PUBLISH_PROXY                        七牛直连过慢时的上传代理,例如
#                                        http://127.0.0.1:7890(只作用于 s5cmd)
#
# 约定(arch 只允许字母/数字/下划线,且必须与门户查询的 arch 一致):
#   OSS key: pkg/QCopy/qcopy-<platform>-<arch>-<version>.<ext>
#   落库:    POST /api/v1/app-versions  {version, arch, ossUrl}
#   arch:    macos_arm64 / macos_x64 / windows_x64 / windows_arm64 / linux_amd64 /
#            android_arm64 / ios_arm64
#            (可用 MACOS_ARCH / WINDOWS_ARCH / LINUX_ARCH / ANDROID_ARCH /
#            IOS_ARCH 覆盖)
set -euo pipefail

export PATH="/usr/bin:/bin:$PATH"
cd "$(dirname "$0")"

usage() {
  sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}
die() { echo "错误: $*" >&2; exit 1; }
warn() { echo "!! $*" >&2; }

OSS_ENDPOINT="https://s3.ap-southeast-1.qiniucs.com"
OSS_REGION="as0"
OSS_BUCKET="oecho-pub"
OSS_PUBLIC_BASE="https://oecho-assets-pub.dddo.top"
OSS_PREFIX="pkg/QCopy"
# 落库 API 基址不再写默认值:仓库是公开的,TaiChi 端点只经环境变量/oss.txt 提供
REG_API_BASE="${REG_API_BASE:-}"
S5CMD_VERSION="2.3.0"

MACOS_ARCH="${MACOS_ARCH:-macos_arm64}"
WINDOWS_ARCH="${WINDOWS_ARCH:-windows_x64}"
LINUX_ARCH="${LINUX_ARCH:-linux_amd64}"
ANDROID_ARCH="${ANDROID_ARCH:-android_arm64}"
IOS_ARCH="${IOS_ARCH:-ios_arm64}"

ONLY=""
ARCH_OVERRIDE=""
APP_ID="${PORTAL_APP_ID:-}"
SKIP_UPLOAD=0
SKIP_REGISTER=0
DRY_RUN=0
INPUTS=""

while [ $# -gt 0 ]; do
  case "$1" in
    --only)       [ $# -ge 2 ] || die "--only 缺参数"; ONLY="$2"; shift ;;
    --arch)       [ $# -ge 2 ] || die "--arch 缺参数"; ARCH_OVERRIDE="$2"; shift ;;
    --app-id)     [ $# -ge 2 ] || die "--app-id 缺参数"; APP_ID="$2"; shift ;;
    --api)        [ $# -ge 2 ] || die "--api 缺参数"; REG_API_BASE="$2"; shift ;;
    --skip-upload)   SKIP_UPLOAD=1 ;;
    --skip-register) SKIP_REGISTER=1 ;;
    --dry-run)       DRY_RUN=1 ;;
    -h|--help)       usage 0 ;;
    -*)              echo "错误: 未知参数: $1" >&2; usage 1 ;;
    *)               INPUTS="$INPUTS $1" ;;
  esac
  shift
done

# ---- 凭证 ----

OSS_FILE="../../oss.txt"
if [ -f "$OSS_FILE" ]; then
  [ -n "${OSS_AK:-}" ] || OSS_AK="$(sed -n 's/^AK:[[:space:]]*//p' "$OSS_FILE" | head -1 | tr -d '[:space:]')"
  [ -n "${OSS_SK:-}" ] || OSS_SK="$(sed -n 's/^SK:[[:space:]]*//p' "$OSS_FILE" | head -1 | tr -d '[:space:]')"
  [ -n "$APP_ID" ] || APP_ID="$(sed -n 's/^PORTAL_APP_ID:[[:space:]]*//p' "$OSS_FILE" | head -1 | tr -d '[:space:]')"
  [ -n "${PORTAL_APP_SECRET:-}" ] || PORTAL_APP_SECRET="$(sed -n 's/^PORTAL_APP_SECRET:[[:space:]]*//p' "$OSS_FILE" | head -1 | tr -d '[:space:]')"
  [ -n "$REG_API_BASE" ] || REG_API_BASE="$(sed -n 's/^REG_API_BASE:[[:space:]]*//p' "$OSS_FILE" | head -1 | tr -d '[:space:]')"
fi
if [ "$DRY_RUN" != 1 ]; then
  [ -n "${OSS_AK:-}" ] && [ -n "${OSS_SK:-}" ] ||
    die "缺 OSS_AK/OSS_SK(环境变量,或仓库根 oss.txt 的 AK:/SK: 两行)"
fi

if [ "$SKIP_REGISTER" != 1 ] && [ "$DRY_RUN" != 1 ]; then
  [ -n "$REG_API_BASE" ] || die "缺 REG_API_BASE(落库 API 基址:环境变量/--api/oss.txt 的 REG_API_BASE: 行;刻意不写死在脚本里)"
  [ -n "$APP_ID" ] || die "缺 PORTAL_APP_ID(或用 --app-id;TaiChi 应用管理里获取)"
  [ -n "${PORTAL_APP_SECRET:-}" ] || die "缺 PORTAL_APP_SECRET(与门户推送同一套密钥)"
fi

# 三域直连,避免代理改写 SigV4 请求(与 LnZip/QCopy CI 一致);
# 落库域名不写死,从 REG_API_BASE 派生(没配则只有 OSS 两域)。
DIRECT_HOSTS="s3.ap-southeast-1.qiniucs.com,oecho-assets-pub.dddo.top"
[ -n "$REG_API_BASE" ] &&
  DIRECT_HOSTS="$DIRECT_HOSTS,$(printf '%s' "$REG_API_BASE" | sed -E 's#^[a-zA-Z][a-zA-Z0-9+.-]*://([^/]+).*#\1#')"
no_proxy="${no_proxy:+${no_proxy},}${DIRECT_HOSTS}"
export no_proxy NO_PROXY="$no_proxy"

# ---- 产物识别 ----

[ -n "${INPUTS// /}" ] || INPUTS="build/dist"

FILES=""
for input in $INPUTS; do
  if [ -d "$input" ]; then
    found="$(find "$input" -maxdepth 1 -type f \
      \( -name 'qcopy-*.dmg' -o -name 'qcopy-*-setup.exe' \
         -o -name 'qcopy-*.deb' -o -name 'qcopy-*.apk' \
         -o -name 'qcopy-*.ipa' \) | sort)"
    [ -n "$found" ] || die "目录下没有可发布的产物: $input"
    FILES="$FILES $(printf '%s' "$found" | tr '\n' ' ')"
  elif [ -f "$input" ]; then
    FILES="$FILES $input"
  else
    die "产物不存在: $input"
  fi
done

detect_platform() {
  case "$1" in
    *-macos-*.dmg)                echo macos ;;
    *-windows-*-setup.exe|*-windows-*.exe) echo windows ;;
    *-linux-*.deb)                echo linux ;;
    *-android-*.apk)              echo android ;;
    *-ios-*.ipa)                  echo ios ;;
    *) return 1 ;;
  esac
}

arch_for() {
  local platform="$1" base="$2"
  case "$platform" in
    macos)   case "$base" in
               *-macos-x64-*) echo macos_x64 ;;
               *-macos-universal-*) echo macos_universal ;;
               *) echo "$MACOS_ARCH" ;;
             esac ;;
    windows) case "$base" in *-arm64-*) echo windows_arm64 ;; *) echo "$WINDOWS_ARCH" ;; esac ;;
    linux)   case "$base" in *-arm64-*|*-aarch64-*) echo linux_arm64 ;; *) echo "$LINUX_ARCH" ;; esac ;;
    android) case "$base" in
               *-android-universal-*) echo android_universal ;;
               *) echo "$ANDROID_ARCH" ;;
             esac ;;
    ios)     echo "$IOS_ARCH" ;;
  esac
}

version_of() {
  local base ver
  base="$(basename "$1")"
  ver="$(printf '%s' "$base" | sed -n 's/.*-\([0-9][0-9]*\(\.[0-9][0-9]*\)\{1,3\}\).*/\1/p' | head -1)"
  if [ -z "$ver" ]; then
    ver="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -1 | tr -d "'\"[:space:]")"
    ver="${ver%%+*}"
  fi
  [ -n "$ver" ] || return 1
  echo "$ver"
}

oss_key_of() { # platform arch version ext
  local platform="$1" arch="$2" ver="$3" casebase="$4"
  local archseg="${arch#${platform}_}"
  archseg="${archseg//_/-}"
  case "$platform" in
    windows) echo "$OSS_PREFIX/qcopy-windows-${archseg}-${ver}-setup.exe" ;;
    *)       echo "$OSS_PREFIX/qcopy-${platform}-${archseg}-${ver}.${casebase}" ;;
  esac
}

# ---- s5cmd ----

S5CMD_BIN=""
find_s5cmd() {
  if [ -n "${S5CMD:-}" ] && [ -x "$S5CMD" ]; then echo "$S5CMD"; return 0; fi
  if command -v s5cmd >/dev/null 2>&1; then command -v s5cmd; return 0; fi
  local os_tag cached
  case "$(uname -m)" in
    arm64) os_tag="macOS-arm64" ;;
    *)     os_tag="macOS-64bit" ;;
  esac
  case "$(uname -s)" in
    Linux)
      case "$(uname -m)" in
        aarch64|arm64) os_tag="Linux-arm64" ;;
        *)             os_tag="Linux-64bit" ;;
      esac ;;
  esac
  cached="$HOME/.cache/qcopy-publish/s5cmd/$S5CMD_VERSION/s5cmd"
  [ -x "$cached" ] && { echo "$cached"; return 0; }
  return 1
}

ensure_s5cmd() {
  [ "$SKIP_UPLOAD" = 1 ] && return 0
  S5CMD_BIN="$(find_s5cmd)" && return 0
  local os_tag tarball tmp
  case "$(uname -s)" in
    Darwin) os_tag="$( [ "$(uname -m)" = arm64 ] && echo macOS-arm64 || echo macOS-64bit )" ;;
    Linux)  os_tag="$( [ "$(uname -m)" = aarch64 ] && echo Linux-arm64 || echo Linux-64bit )" ;;
    *) die "s5cmd 不可用——先安装 s5cmd(如 brew install s5cmd)" ;;
  esac
  tarball="s5cmd_${S5CMD_VERSION}_${os_tag}.tar.gz"
  # 裸 mktemp(GNU/BSD 通吃):GNU 的 -t 模板必须含 XXX,`mktemp -t s5cmd` 在
  # ubuntu runner 上直接报「too few X's」秒死;set -e 下等于发布链全断。
  tmp="$(mktemp)"
  echo ">> 下载 s5cmd $S5CMD_VERSION ($os_tag)..."
  curl -fL --retry 5 --retry-delay 3 --retry-all-errors --connect-timeout 20 \
    "https://github.com/peak/s5cmd/releases/download/v${S5CMD_VERSION}/${tarball}" -o "$tmp" ||
    die "s5cmd 下载失败——手动安装: brew install s5cmd"
  mkdir -p "$(dirname "$HOME/.cache/qcopy-publish/s5cmd/$S5CMD_VERSION/s5cmd")"
  tar xzf "$tmp" -C "$(dirname "$HOME/.cache/qcopy-publish/s5cmd/$S5CMD_VERSION/s5cmd")" s5cmd
  chmod +x "$HOME/.cache/qcopy-publish/s5cmd/$S5CMD_VERSION/s5cmd"
  rm -f "$tmp"
  S5CMD_BIN="$HOME/.cache/qcopy-publish/s5cmd/$S5CMD_VERSION/s5cmd"
}

ensure_s5cmd

# ---- 上传 / 落库 ----

upload_one() { # $1 file  $2 key
  local file="$1" key="$2"
  export AWS_ACCESS_KEY_ID="$OSS_AK" AWS_SECRET_ACCESS_KEY="$OSS_SK"
  # s5cmd 无 --region 旗标;region 只认 AWS SDK 环境变量并参与 SigV4 签名,
  # 不对会 403 SignatureDoesNotMatch(勿删)。
  export AWS_REGION="$OSS_REGION" AWS_DEFAULT_REGION="$OSS_REGION"
  echo "   上传: $key"
  if [ -n "${PUBLISH_PROXY:-}" ]; then
    # 仅上传走代理(本地 Clash 类);qiniu 的 SigV4 在 CONNECT 隧道内不受影响。
    no_proxy="" NO_PROXY="" HTTP_PROXY="$PUBLISH_PROXY" HTTPS_PROXY="$PUBLISH_PROXY" \
      "$S5CMD_BIN" --endpoint-url "$OSS_ENDPOINT" cp "$file" "s3://$OSS_BUCKET/$key" >/dev/null
  else
    "$S5CMD_BIN" --endpoint-url "$OSS_ENDPOINT" cp "$file" "s3://$OSS_BUCKET/$key" >/dev/null
  fi
}

verify_public() { # $1 key
  local url="$OSS_PUBLIC_BASE/$1" code bad="" try proxy=()
  [ -n "${PUBLISH_PROXY:-}" ] && proxy=(-x "$PUBLISH_PROXY")
  for try in 1 2 3; do
    code="$(curl -s -o /dev/null -w '%{http_code}' -I \
      --connect-timeout 20 --max-time 60 "$url" || true)"
    [ "$code" = 200 ] && { echo "   公网 OK: $url"; return 0; }
    case "$code" in 4*) bad="$code" ;; esac
    if [ -n "${PUBLISH_PROXY:-}" ]; then
      code="$(curl -s -o /dev/null -w '%{http_code}' -I ${proxy[@]+"${proxy[@]}"} \
        --connect-timeout 20 --max-time 60 "$url" || true)"
      [ "$code" = 200 ] && { echo "   公网 OK: $url"; return 0; }
      case "$code" in 4*) bad="$code" ;; esac
    fi
    sleep 2
  done
  [ -n "$bad" ] && die "公网不可下载 HTTP $bad: $url (403=桶/域名鉴权,404=CDN 未生效)"
  warn "公网校验网络错误(000)。上传已完成。请稍后手动确认: $url"
}

register_one() { # $1 arch  $2 url  $3 version
  local resp code payload proxy=()
  payload="$(printf '{"version":"%s","arch":"%s","ossUrl":"%s"}' "$3" "$1" "$2")"
  resp="$(mktemp)"
  reg_curl() {
    curl -s -o "$resp" -w '%{http_code}' \
      --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 20 --max-time 120 \
      -X POST "$REG_API_BASE/api/v1/app-versions" \
      -H "X-App-Id: $APP_ID" \
      -H "X-App-Secret: $PORTAL_APP_SECRET" \
      -H 'Content-Type: application/json' \
      --data-binary "$payload" ${proxy[@]+"${proxy[@]}"} || true
  }
  code="$(reg_curl)"
  if [ "$code" = 000 ] && [ -n "${PUBLISH_PROXY:-}" ]; then
    proxy=(-x "$PUBLISH_PROXY")
    code="$(reg_curl)"
  fi
  if [ "$code" != 200 ] || ! grep -Eq '"success" *: *true' "$resp"; then
    cat "$resp" 2>/dev/null; echo
    rm -f "$resp"
    die "落库失败 HTTP $code(401=凭证错/密钥被重置 400=arch 含非法字符等)"
  fi
  rm -f "$resp"
  echo "   已落库: arch=$1 version=$3"
}

echo "=== QCopy 发布: OSS $OSS_BUCKET/$OSS_PREFIX${REG_API_BASE:+ → 落库 $REG_API_BASE} ==="
[ -n "$APP_ID" ] && echo "appId: $APP_ID"
[ -n "$ONLY" ] && echo "仅平台: $ONLY"
echo

COUNT=0
for f in $FILES; do
  base="$(basename "$f")"
  platform="$(detect_platform "$base")" || { warn "跳过不识别的文件: $base"; continue; }
  [ -n "$ONLY" ] && [ "$ONLY" != "$platform" ] && continue
  arch="$ARCH_OVERRIDE"
  [ -n "$arch" ] || arch="$(arch_for "$platform" "$base")"
  case "$arch" in
    *[!a-z0-9_]*) die "arch 只允许小写字母/数字/下划线: $arch" ;;
  esac
  version="$(version_of "$f")" || die "无法确定版本号: $base"
  ext="$(printf '%s' "$base" | sed 's/.*\.//')"
  key="$(oss_key_of "$platform" "$arch" "$version" "$ext")"
  url="$OSS_PUBLIC_BASE/$key"

  echo ">> $base"
  echo "   platform=$platform arch=$arch version=$version"
  echo "   oss: $key"
  COUNT=$((COUNT + 1))

  if [ "$DRY_RUN" = 1 ]; then
    echo "   (dry-run,跳过上传/落库)"
    continue
  fi

  if [ "$SKIP_UPLOAD" != 1 ]; then
    upload_one "$f" "$key"
    verify_public "$key"
  else
    echo "   跳过上传(假定已存在): $url"
  fi

  if [ "$SKIP_REGISTER" != 1 ]; then
    register_one "$arch" "$url" "$version"
  else
    echo "   跳过落库"
  fi
done

[ "$COUNT" -gt 0 ] || die "没有匹配到可发布产物"
echo
echo "=== 完成: $COUNT 个产物 ==="
if [ "$SKIP_REGISTER" != 1 ] && [ "$DRY_RUN" != 1 ] && [ -n "$REG_API_BASE" ]; then
  echo "门户查询示例: $REG_API_BASE/api/v1/app-versions/latest?appId=<appId>&arch=macos_universal"
fi
