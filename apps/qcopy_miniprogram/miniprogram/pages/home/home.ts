// Home page (T-51): connection status + entry points.
import { session_manager } from "../../utils/store/session_manager";
import { load_pairing } from "../../utils/store/storage";

const STATE_LABEL: Record<string, string> = {
  unpaired: "未配对",
  disconnected: "未连接",
  connecting: "连接中…",
  connected: "已连接",
};

Page({
  data: {
    state: "disconnected" as string,
    state_label: "未连接",
    paired: false,
  },

  onLoad() {
    session_manager.on_state_change((s) => {
      this.setData({
        state: s,
        state_label: STATE_LABEL[s] ?? s,
        paired: load_pairing() !== null,
      });
    });
    this.setData({ paired: load_pairing() !== null });
  },

  onShow() {
    session_manager.on_app_show();
  },

  onHide() {
    session_manager.on_app_hide();
  },

  on_connect() {
    session_manager.connect();
  },

  go_pair() {
    wx.navigateTo({ url: "/pages/pair/pair" });
  },

  go_list() {
    wx.navigateTo({ url: "/pages/list/list" });
  },

  go_upload() {
    wx.navigateTo({ url: "/pages/upload/upload" });
  },
});
