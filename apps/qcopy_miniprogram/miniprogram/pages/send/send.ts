// Send file to a friend (T-53): the file already sits in the sandbox
// (downloaded from the hub on the list page) — forward it into any WeChat
// chat via wx.shareFileMessage. Also accepts ?path= from the list page.
Page({
  data: {
    path: "",
    filename: "",
    status: "",
  },

  onLoad(query: { path?: string }) {
    const path = query.path ? decodeURIComponent(query.path) : "";
    this.setData({
      path,
      filename: path.split("/").pop() ?? "",
    });
  },

  /** Re-download prompt lives on the list page; here we just forward. */
  on_share_to_chat() {
    const { path, filename } = this.data;
    if (!path) {
      this.setData({ status: "没有可发送的文件(先在列表页下载)" });
      return;
    }
    wx.shareFileMessage({
      filePath: path,
      fileName: filename || "qcopy-file",
      success: () => this.setData({ status: "已发送给朋友" }),
      fail: (res) => this.setData({ status: `发送失败:${res.errMsg}` }),
    });
  },

  /** Save a copy to the mini program's saved files for later access. */
  on_keep_copy() {
    const { path } = this.data;
    if (!path) return;
    const fs = wx.getFileSystemManager();
    fs.saveFile({
      tempFilePath: path,
      success: (res) => this.setData({ status: `已保存:${res.savedFilePath}` }),
      fail: (res) => this.setData({ status: `保存失败:${res.errMsg}` }),
    });
  },
});
