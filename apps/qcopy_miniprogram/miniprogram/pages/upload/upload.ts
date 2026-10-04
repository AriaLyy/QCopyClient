// Chat-file upload page (T-54): choose from a WeChat conversation →
// chunked UPLOAD_CHUNK → PUSH_CLIP; live broadcast feed below.
import { session_manager } from "../../utils/store/session_manager";
import { upload_file } from "../../utils/protocol/upload";
import { serde_json_value } from "../../utils/protocol/codec";

interface BroadcastRow {
  preview: string;
  time: string;
}

function guess_mime(filename: string): string {
  const ext = filename.split(".").pop()?.toLowerCase() ?? "";
  const map: { [ext: string]: string } = {
    pdf: "application/pdf",
    png: "image/png",
    jpg: "image/jpeg",
    jpeg: "image/jpeg",
    gif: "image/gif",
    zip: "application/zip",
    txt: "text/plain",
    doc: "application/msword",
    docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    mp4: "video/mp4",
  };
  return map[ext] ?? "application/octet-stream";
}

Page({
  data: {
    busy: false,
    progress: "",
    status: "",
    broadcasts: [] as BroadcastRow[],
  },

  private_unsubscribe: null as (() => void) | null,

  onLoad() {
    this.private_unsubscribe = session_manager.on_broadcast((e) => {
      const p = (e.payload ?? {}) as { [k: string]: serde_json_value };
      const filename = String(p["filename"] ?? p["payload"] ?? "").slice(0, 60);
      const row: BroadcastRow = {
        preview: filename || `记录 ${String(p["id"] ?? "").slice(0, 8)}`,
        time: new Date().toLocaleTimeString(),
      };
      this.setData({ broadcasts: [row, ...this.data.broadcasts].slice(0, 20) });
    });
  },

  onUnload() {
    this.private_unsubscribe?.();
  },

  on_choose_and_send() {
    if (this.data.busy) return;
    if (session_manager.current_state !== "connected") {
      this.setData({ status: "未连接——回首页连接中枢" });
      return;
    }
    wx.chooseMessageFile({
      count: 1,
      type: "file",
      success: (res) => {
        const file = res.tempFiles[0];
        const filename = file.name || `file-${Date.now()}`;
        this.setData({ busy: true, progress: "读取文件…" });
        void upload_file(file.path, filename, guess_mime(filename))
          .then((r) => {
            this.setData({
              busy: false,
              progress: "",
              status: `已发送:${r.filename}(${Math.round(r.size / 1024)}KB, key ${r.storage_key.slice(0, 8)}…)`,
            });
            wx.showToast({ title: "已发送到设备", icon: "success" });
          })
          .catch((e: Error) => {
            this.setData({ busy: false, progress: "", status: `发送失败:${e.message}` });
          });
      },
      fail: () => this.setData({ status: "未选择文件" }),
    });
  },
});
