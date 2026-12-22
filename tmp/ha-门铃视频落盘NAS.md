# 小米门锁/可视门铃视频自动落盘 NAS（Home Assistant Container）

## 来源文章

- 主来源（方案与改进脚本出处）：https://bbs.hassbian.com/thread-20022-1-1.html 《【立省100%】小米系门铃本地存储》
- Xiaomi Miot Auto 集成（**必须 master 分支**）：https://github.com/al-one/hass-xiaomi-miot
- v1.1.5 登录回归修复 PR（截至 2026-10 未发版，只能用 master）：
  - https://github.com/al-one/hass-xiaomi-miot/pull/2948
  - https://github.com/al-one/hass-xiaomi-miot/pull/2950
  - https://github.com/al-one/hass-xiaomi-miot/pull/2995
- stream_address 云端回归记录（chuangmi 设备的 spec 流路径；loock 的 motion 路径不受影响，但说明该 API 面在收紧）：https://github.com/al-one/hass-xiaomi-miot/issues/2890
- ffmpeg 转码容器参考（思路来源，2024-03 停更）：https://github.com/wz1st/save_doorbell_video

## 适用设备与环境

- 锁：鹿客 `loock.lock.t2pv1`（小米门锁 M20 大屏猫眼版，带可视门铃）。miot auto 对 is_doorbell 类设备走 **motion stream** 特殊路径（靠云端消息 fileId 拼 m3u8 地址），不依赖 MIoT 规范里的视频属性——规范里没有视频属性的锁/猫眼也能出 camera 实体
- Home Assistant **Container**（Docker），宿主机 fnOS（Debian bookworm）
- 三个关键前提：
  1. miot auto 用 **master 版**覆盖 `custom_components/xiaomi_miot`（v1.1.5 有"验证码登录后 ssecurity 会话错乱"回归：api.io.mi.com 全部报 `invalid signature`，`check_new_msg` 挂掉 → 整条落盘链路断）
  2. compose 里小米云域名绕开代理：`no_proxy: "mi.com,xiaomi.com,miot-spec.org"`（容器有全局代理时必须加，否则间歇性签名失败）
  3. compose 挂载存储卷：`- /vol4/1000/Backup/小米门锁:/media/doorbell`

## 落盘流程

1. 门铃按下 → 锁将事件视频上传到小米云
2. miot auto 云轮询 `v2/message/v2/check_new_msg`（约 60 秒一轮）取到新消息
3. camera 实体 `camera.loock_t2pv1_559c_video_doorbell` 属性更新：`motion_video_time`（事件时间）、`stream_address`（云 m3u8 地址，AES-128 加密、段间 `#EXT-X-DISCONTINUITY`）
4. HA 自动化：触发器 = 该实体 `motion_video_time` 属性变化 → 延时 8 秒（等云端视频转码完成）
5. 动作调 `shell_command` → 执行 `/config/scripts/xiaomi_video_autosave.sh <stream_address> <motion_video_time>`
6. 脚本：curl 拉全量 m3u8 → 按 `#EXTINF` 切成单段小播放列表 → 逐段 ffmpeg 转码解密 → concat 合并 → mp4 落 `/media/doorbell`（宿主 `/vol4/1000/Backup/小米门锁`）→ 重写 `manifest.json`
7. 500 条滚动上限，超限删最旧（只统计 mp4）

**端到端时延**：按门铃到文件出现约 **80 秒**（云轮询 ~60s + 延时 8s + 下载转码），验证时预留这个窗口。
**实测样本**：4 段 / 播放时长 9.04s / 3.38MB，AES-128 解密全片成功。

## 配置三件套

**① docker-compose.yml（节选）**

```yaml
services:
  homeassistant:
    volumes:
      - /vol4/1000/Backup/小米门锁:/media/doorbell
    environment:
      no_proxy: "mi.com,xiaomi.com,miot-spec.org"
```

**② configuration.yaml**

```yaml
shell_command:
  doorbell_video_autosave: '/config/scripts/xiaomi_video_autosave.sh "{{ state_attr(''camera.loock_t2pv1_559c_video_doorbell'', ''stream_address'') }}" "{{ state_attr(''camera.loock_t2pv1_559c_video_doorbell'', ''motion_video_time'') }}"'
```

**③ automations.yaml（落盘独立成条；推送/通知等辅助动作绝不放进同一条自动化——曾因 notify 服务报错（服务不存在/schema 校验）把整条链炸断，`continue_on_error` 拦不住 schema 校验错）**

```yaml
- alias: 门铃视频落盘
  id: doorbell_video_save
  trace:
    stored_traces: 10
  trigger:
    - platform: state
      entity_id: camera.loock_t2pv1_559c_video_doorbell
      attribute: motion_video_time
  condition: []
  action:
    - delay:
        seconds: 8
    - service: shell_command.doorbell_video_autosave
      data: {}
  mode: queued
```

## 脚本 xiaomi_video_autosave.sh（/config/scripts/，容器内执行）

```bash
#! /bin/bash
# 小米/鹿客门铃视频自动保存（m3u8 逐段转码合并版 + manifest 更新）
# 用法: xiaomi_video_autosave.sh <m3u8地址> <motion_video_time时间戳>
# 容器内存储 /media/doorbell == 宿主 /vol4/1000/Backup/小米门锁
# 该目录同时挂到 /config/www/doorbell_videos 供 /local HTTP 访问

##### setting section ######
path="/media/doorbell/"
video_limit=500
temp_path="/tmp/doorbell/"
###########################

rm -rf "$temp_path"
mkdir -p "$temp_path" "$path"

video_url="$1"
raw_file_name=$(echo "$2" | sed 's/[^0-9]//g')
file_name="${path}${raw_file_name}.mp4"

gen_manifest() {
  {
    printf '['
    first=1
    for f in $(ls -t "$path"*.mp4 2>/dev/null); do
      [ $first -eq 0 ] && printf ','
      printf '"%s"' "$(basename "$f")"
      first=0
    done
    printf ']'
  } > "${path}manifest.json"
}

## 滚动删除超限旧视频（只统计 mp4）
current_file_size=$(ls "$path" | grep -c '\.mp4$')
if [ "$current_file_size" -ge "$video_limit" ]; then
  ls "$path" -tr | grep '\.mp4$' | head -n $((current_file_size - video_limit + 1)) | sed "s/^/${path//\//\\\/}/g" | xargs rm
fi

curl -sS --max-time 20 "$video_url" > "${temp_path}m3u8"

## 空播放列表 = 云端回归(返回空m3u8)或地址失效，快速失败
segment_count=$(grep -c "#EXTINF" "${temp_path}m3u8")
if [ "$segment_count" -eq 0 ]; then
  echo "ERROR: m3u8 has no segments, url may be expired or cloud regression. content:" >&2
  head -5 "${temp_path}m3u8" >&2
  exit 1
fi

ts_position_list=($(grep -n "#EXTINF" "${temp_path}m3u8" | cut -d ":" -f 1))
head_end_position=$(expr ${ts_position_list[0]} - 1)
tail_postion=$(cat "${temp_path}m3u8" | wc -l)

for ((i = 0; i < ${#ts_position_list[@]}; i++)); do
  start=${ts_position_list[i]}
  if [ $(expr $i + 1) -eq ${#ts_position_list[@]} ]; then
    end=$(expr $tail_postion - 1)
  else
    end=$(expr ${ts_position_list[i + 1]} - 1)
  fi

  sed -n "1,${head_end_position}p" "${temp_path}m3u8" >> "${temp_path}${i}.m3u8"
  sed -n "${start},${end}p" "${temp_path}m3u8" >> "${temp_path}${i}.m3u8"
  echo "#EXT-X-ENDLIST" >> "${temp_path}${i}.m3u8"

  ffmpeg -hide_banner -loglevel error -y \
    -protocol_whitelist 'file,crypto,data,https,tls,tcp' \
    -allowed_segment_extensions ALL -extension_picky 0 \
    -i "${temp_path}${i}.m3u8" "${temp_path}${i}.mp4"

  echo "file '${temp_path}${i}.mp4'" >> "${temp_path}list"
done

if ffmpeg -hide_banner -loglevel error -y -f concat -safe 0 -i "${temp_path}list" -c copy "$file_name"; then
  gen_manifest
  echo "saved: $file_name"
else
  echo "ERROR: concat failed for $file_name" >&2
  exit 1
fi
```

## 落盘链路排坑清单

- 云接口报 `invalid signature` → 先怀疑 v1.1.5 登录回归（升 master），再查代理（no_proxy 是否覆盖 mi.com）
- 直连 `ffmpeg -i <m3u8>` 只存到 1-2 秒 → 段间 `#EXT-X-DISCONTINUITY` 所致，必须逐段切割再 concat
- 空 m3u8（地址过期/云回归）→ 脚本快速失败退出，不产出残缺文件；重试需新一次门铃事件生成新地址
- HA 重启窗口内的属性更新不会触发 state 自动化——按门铃别撞上容器重启
- 查历史状态：recorder 数据库 `states JOIN states_meta`（`entity_id` 列已废弃恒为 NULL）
- `manifest.json` 供前端展示页读文件列表，纯落盘场景可忽略但删了也会被脚本重建
- shell_command 脚本从 Windows 传到 Linux 注意行尾（CRLF 会静默失败），落地后 `bash -n` 校验
