// Clipboard/file list (T-52): SYNC pull, search, copy, pin/delete, download.
import { session_manager } from "../../utils/store/session_manager";
import { ClipRecord, delete_record, download_blob, pin_record, save_to_sandbox, sync_batch } from "../../utils/protocol/sync_api";

interface ListRow {
  id: string;
  server_ts: number;
  preview: string;
  meta: string;
  type: string;
  storage_key: string | null;
  payload: string | null;
  pinned: boolean;
}

Page({
  data: {
    rows: [] as ListRow[],
    query: "",
    loading: false,
    downloading_id: "",
  },

  private_unsubscribe: null as (() => void) | null,
  private_cursor: 0,

  onLoad() {
    this.private_unsubscribe = session_manager.on_broadcast(() => {
      // A peer pushed something new — refresh from cursor 0 merge.
      void this.refresh();
    });
  },

  onUnload() {
    this.private_unsubscribe?.();
  },

  onShow() {
    void this.refresh();
  },

  on_query(e: WechatMiniprogram.Input) {
    this.setData({ query: e.detail.value });
  },

  filtered(rows: ListRow[]): ListRow[] {
    const q = this.data.query.trim().toLowerCase();
    if (!q) return rows;
    return rows.filter((r) => r.preview.toLowerCase().includes(q));
  },

  async refresh(): Promise<void> {
    if (this.data.loading) return;
    if (session_manager.current_state !== "connected") {
      this.setData({ status: "未连接——回首页连接中枢" });
      return;
    }
    this.setData({ loading: true, status: "" });
    try {
      const batch = await sync_batch(this.private_cursor);
      const merged = [...this.collect_rows(), ...batch.records.map((r) => this.to_row(r))];
      // Dedup by id, newest first.
      const seen = new Set<string>();
      const rows = merged
        .filter((r) => (seen.has(r.id) ? false : (seen.add(r.id), true)))
        .sort((a, b) => b.server_ts - a.server_ts);
      this.private_cursor = Math.max(this.private_cursor, batch.next_cursor);
      this.setData({ rows, loading: false });
    } catch (e) {
      this.setData({ loading: false, status: `同步失败:${(e as Error).message}` });
    }
  },

  collect_rows(): ListRow[] {
    return this.data.rows;
  },

  to_row(r: ClipRecord): ListRow {
    const isFile = r.type === "file_small" || r.type === "file_large";
    return {
      id: r.id,
      server_ts: r.server_ts,
      preview: r.payload ? r.payload.slice(0, 80) : isFile ? `[文件] ${r.blob_storage_key?.slice(0, 12)}…` : `[${r.type}]`,
      meta: new Date(r.server_ts).toLocaleString(),
      type: r.type,
      storage_key: r.blob_storage_key,
      payload: r.payload,
      pinned: r.pinned,
    };
  },

  on_copy(e: WechatMiniprogram.Touch) {
    const id = String(e.currentTarget.dataset.id);
    const row = this.data.rows.find((r) => r.id === id);
    if (!row) return;
    wx.setClipboardData({
      data: row.payload ?? row.preview,
      success: () => wx.showToast({ title: "已复制", icon: "success" }),
    });
  },

  async on_pin(e: WechatMiniprogram.Touch) {
    const id = String(e.currentTarget.dataset.id);
    const row = this.data.rows.find((r) => r.id === id);
    if (!row) return;
    if (await pin_record(id, !row.pinned)) {
      const rows = this.data.rows.map((r) => (r.id === id ? { ...r, pinned: !r.pinned } : r));
      this.setData({ rows });
    }
  },

  async on_delete(e: WechatMiniprogram.Touch) {
    const id = String(e.currentTarget.dataset.id);
    if (await delete_record(id)) {
      this.setData({ rows: this.data.rows.filter((r) => r.id !== id) });
    }
  },

  async on_download(e: WechatMiniprogram.Touch) {
    const id = String(e.currentTarget.dataset.id);
    const row = this.data.rows.find((r) => r.id === id);
    if (!row?.storage_key || this.data.downloading_id) return;
    this.setData({ downloading_id: id, status: "下载中…" });
    try {
      const bytes = await download_blob(row.storage_key);
      const path = save_to_sandbox(bytes, `${id}.bin`);
      this.setData({ downloading_id: "", status: `已下载:${path}` });
      // Send-to-friend flow lives in pages/send (T-53).
      wx.navigateTo({ url: `/pages/send/send?path=${encodeURIComponent(path)}` });
    } catch (err) {
      this.setData({ downloading_id: "", status: `下载失败:${(err as Error).message}` });
    }
  },
});
