#!/usr/bin/env bash
# 运行到 Android 设备：枚举当前连接的设备 → 单台直用 / 多台菜单选择 → flutter run。
#
# 入口:
#   cmd / 资源管理器:  apps\qcopy_app\run-android.cmd   （自动转调 Git Bash）
#   Git Bash:          ./apps/qcopy_app/run-android.sh
#
# 用法:
#   ./run-android.sh                 # 枚举设备；1 台直接运行，多台出菜单选择
#   ./run-android.sh --release       # release 模式（其余参数原样透传给 flutter run）
#   ./run-android.sh --device <id>   # 跳过菜单，直接指定设备 id（flutter devices 第一列）
#   ./run-android.sh --list          # 只列设备不运行
#   ./run-android.sh --dry-run       # 打印将要执行的 flutter 命令，不实际运行
#
# 环境变量:
#   FLUTTER_BIN  指定 flutter 可执行文件（默认 PATH，回退 ~/fvm/default/bin）
#
# ⚠ 本机 flutter 为 ohos fork（D:\ohos\flutter）：**bash 入口**触发 SDK 重建时会
#   下载 Linux 版 dart-sdk（无 dart.exe），随后所有 flutter 命令卡 pub-upgrade。
#   修复：cmd 运行 `D:\ohos\flutter\bin\flutter.bat --version`（删
#   bin/cache/dart-sdk 与 *dart-sdk*.stamp 后重拉 Windows 版）。
set -euo pipefail

# 由 cmd 直接拉起时 PATH 里可能没有 Git 的 usr/bin（awk/grep/sort 会解析到
# Windows 同名工具），强制 GNU 工具链优先。
export PATH="/usr/bin:/bin:$PATH"

APP="$(cd "$(dirname "$0")" && pwd)"

MODE_ARGS=(--debug)
FORCE_DEVICE=""
LIST_ONLY=0
DRY_RUN=0
EXTRA=()

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-1}"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --release) MODE_ARGS=(--release) ;;
    --debug) MODE_ARGS=(--debug) ;;
    --device) FORCE_DEVICE="${2:?--device 需要一个设备 id}"; shift ;;
    --list) LIST_ONLY=1 ;;
    --dry-run) DRY_RUN=1 ;;
    -h|--help) usage 0 ;;
    *) EXTRA+=("$1") ;;
  esac
  shift
done

# ---------------------------------------------------------------------------
# 工具链（与根 start.sh 同规则）
# ---------------------------------------------------------------------------
if [[ -n "${FLUTTER_BIN:-}" ]]; then
  :
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER_BIN="$(command -v flutter)"
elif [[ -x "$HOME/fvm/default/bin/flutter" ]]; then
  FLUTTER_BIN="$HOME/fvm/default/bin/flutter"
else
  echo "找不到 flutter——请安装 Flutter SDK 或设置 FLUTTER_BIN。" >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# 枚举 Android 设备
# ---------------------------------------------------------------------------
# `flutter devices` 行格式: "  <name> (mobile) • <id> • <platform> • <备注>"，
# Android 真机/模拟器的 platform 列形如 android-arm64 / android-x64。
DEVICES_RAW="$("$FLUTTER_BIN" devices 2>/dev/null | grep ' • ' | grep 'android-' || true)"

# 无线 adb 会休眠掉线：枚举为空时查 mDNS 广播逐个重连（僵尸广播会拒绝连接，
# 必须试到成功为止；服务名含空格，按 tab 取末列才是 ip:port）。
if [[ -z "$DEVICES_RAW" ]]; then
  ADB_BIN="$(command -v adb || true)"
  if [[ -n "$ADB_BIN" ]]; then
    mdns_targets="$("$ADB_BIN" mdns services 2>/dev/null | awk -F'\t' '/_adb-tls-connect\._tcp/ {print $NF}')"
    for t in $mdns_targets; do
      echo "检测到无线 adb 广播（$t），尝试重连…"
      if "$ADB_BIN" connect "$t" >/dev/null 2>&1; then
        sleep 2
        DEVICES_RAW="$("$FLUTTER_BIN" devices 2>/dev/null | grep ' • ' | grep 'android-' || true)"
        [[ -n "$DEVICES_RAW" ]] && break
      fi
    done
  fi
fi

if [[ -z "$DEVICES_RAW" ]]; then
  echo "没有检测到 Android 设备。排查：" >&2
  echo "  - USB:  adb devices（确认已授权调试）" >&2
  echo "  - 无线: 手机 设置→开发者选项→无线调试 保持开启；或 adb connect <ip>:<port>" >&2
  echo "  - 超时: $FLUTTER_BIN devices --device-timeout 15" >&2
  exit 1
fi

IDS=()
LABELS=()
while IFS= read -r line; do
  name="$(printf '%s' "$line" | sed 's/^[[:space:]]*//' | awk -F' • ' '{print $1}' | sed 's/ (mobile)$//;s/ (desktop)$//')"
  id="$(printf '%s' "$line" | awk -F' • ' '{print $2}')"
  os="$(printf '%s' "$line" | awk -F' • ' '{print $4}')"
  IDS+=("$id")
  LABELS+=("$name — ${os:-Android}")
done <<< "$DEVICES_RAW"

# 无线 adb 同一台手机可能有两个传输句柄（IP 式 + mDNS 式），按设备名去重。
# mDNS 句柄可能退化（OS 列显示 "Android null"）且存活期很短——保留 OS 信息
# 完整的那个。
if [[ ${#IDS[@]} -gt 1 ]]; then
  keep_names=()
  keep_ids=()
  keep_labels=()
  for i in "${!IDS[@]}"; do
    name="${LABELS[$i]%% — *}"
    dup_idx=-1
    for j in "${!keep_names[@]}"; do
      [[ "${keep_names[$j]}" == "$name" ]] && dup_idx=$j
    done
    healthy=1
    [[ "${LABELS[$i]}" == *"null"* ]] && healthy=0
    if [[ $dup_idx -lt 0 ]]; then
      keep_names+=("$name")
      keep_ids+=("${IDS[$i]}")
      keep_labels+=("${LABELS[$i]}")
    elif [[ $healthy -eq 1 && "${keep_labels[$dup_idx]}" == *"null"* ]]; then
      keep_ids[$dup_idx]="${IDS[$i]}"
      keep_labels[$dup_idx]="${LABELS[$i]}"
    fi
  done
  IDS=("${keep_ids[@]}")
  LABELS=("${keep_labels[@]}")
fi

select_device() {
  # 返回选中的下标到 SELECTED。
  if [[ ${#IDS[@]} -eq 1 ]]; then
    SELECTED=0
    return
  fi
  echo "检测到 ${#IDS[@]} 台 Android 设备："
  local i
  for i in "${!IDS[@]}"; do
    printf '  [%d] %s\n' "$((i + 1))" "${LABELS[$i]}"
    printf '      id: %s\n' "${IDS[$i]}"
  done
  if ! { exec 3</dev/tty; } 2>/dev/null; then
    echo "无交互终端可选——用 --device <id> 指定上面任一 id。" >&2
    exit 1
  fi
  while true; do
    read -r -p "输入编号选择设备（q 退出）: " ans </dev/tty || ans=q
    [[ "$ans" == "q" || "$ans" == "Q" ]] && { echo "已取消。"; exit 130; }
    if [[ "$ans" =~ ^[0-9]+$ ]] && (( ans >= 1 && ans <= ${#IDS[@]} )); then
      SELECTED=$((ans - 1))
      return
    fi
    echo "无效编号，范围 1..${#IDS[@]}。" >&2
  done
}

DEVICE=""
if [[ -n "$FORCE_DEVICE" ]]; then
  for i in "${!IDS[@]}"; do
    [[ "${IDS[$i]}" == "$FORCE_DEVICE" ]] && DEVICE="$FORCE_DEVICE"
  done
  if [[ -z "$DEVICE" ]]; then
    echo "设备 $FORCE_DEVICE 不在当前连接列表里（--list 查看）。" >&2
    exit 1
  fi
elif [[ $LIST_ONLY -eq 1 ]]; then
  :
else
  select_device
  DEVICE="${IDS[$SELECTED]}"
  echo "→ 使用设备: ${LABELS[$SELECTED]} ($DEVICE)"
fi

if [[ $LIST_ONLY -eq 1 ]]; then
  for i in "${!IDS[@]}"; do
    printf '%s  %s\n' "${IDS[$i]}" "${LABELS[$i]}"
  done
  exit 0
fi

serial_alive() { [[ "$(adb -s "$1" get-state 2>/dev/null)" == "device" ]]; }

# 手机无线调试端口轮换后，mDNS/名称式句柄会变成僵尸（adb 显示 device 但装包
# 时消亡）。运行前按当前 mDNS 广播重连，优先换用新鲜的直连 IP:port 句柄。
if [[ -n "$DEVICE" && $DRY_RUN -eq 0 ]]; then
  ADB_BIN="$(command -v adb || true)"
  if [[ -n "$ADB_BIN" ]]; then
    mdns_targets="$("$ADB_BIN" mdns services 2>/dev/null | awk -F'\t' '/_adb-tls-connect\._tcp/ {print $NF}')"
    for t in $mdns_targets; do
      [[ "$t" == "$DEVICE" ]] && serial_alive "$DEVICE" && break
      if "$ADB_BIN" connect "$t" >/dev/null 2>&1 && serial_alive "$t"; then
        echo "→ 刷新为直连句柄: $t"
        DEVICE="$t"
        break
      fi
    done
    serial_alive "$DEVICE" || { echo "设备 $DEVICE 已不在线。" >&2; exit 1; }
  fi
fi

if [[ $DRY_RUN -eq 1 ]]; then
  echo "[dry-run] (cd $APP && $FLUTTER_BIN run -d $DEVICE ${MODE_ARGS[*]} ${EXTRA[*]:-})"
  exit 0
fi

cd "$APP"
exec "$FLUTTER_BIN" run -d "$DEVICE" "${MODE_ARGS[@]}" ${EXTRA[@]+"${EXTRA[@]}"}
