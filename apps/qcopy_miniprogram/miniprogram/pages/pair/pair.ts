// Pairing page (T-50): scan QR / mDNS list (Android) / manual host:port,
// then PAIR_BY_CODE against the hub LAN gateway.
import { PairingState, load_pairing, clear_pairing } from "../../utils/store/storage";
import { mdns_supported, mdns_to_coords, parse_pair_uri, validate_host_port } from "../../utils/protocol/pair_uri";
import { pair_with_code } from "../../utils/net/lan_client";

interface MdnsRow {
  label: string;
  host: string;
  port: number;
}

Page({
  data: {
    existing: null as PairingState | null,
    manual_addr: "",
    pair_code: "",
    device_name: "",
    mdns_rows: [] as MdnsRow[],
    mdns_scanning: false,
    mdns_ok: mdns_supported(),
    busy: false,
    status: "",
  },

  onLoad() {
    this.setData({ existing: load_pairing() });
  },

  onUnload() {
    this.stop_mdns();
  },

  // ---- input handlers ----

  on_addr_input(e: WechatMiniprogram.Input) {
    this.setData({ manual_addr: e.detail.value });
  },

  on_code_input(e: WechatMiniprogram.Input) {
    this.setData({ pair_code: e.detail.value });
  },

  on_name_input(e: WechatMiniprogram.Input) {
    this.setData({ device_name: e.detail.value });
  },

  // ---- QR path ----

  on_scan_qr() {
    wx.scanCode({
      onlyFromCamera: false,
      success: (res) => {
        const uri = parse_pair_uri(res.result);
        if (!uri) {
          this.setData({ status: "二维码不是 QCopy 配对码" });
          return;
        }
        this.setData({
          manual_addr: `${uri.host}:${uri.port}`,
          status: uri.fp16 ? `已识别中枢 · 指纹 ${uri.fp16.slice(0, 8)}…` : "已识别中枢地址",
        });
      },
      fail: () => this.setData({ status: "扫码已取消" }),
    });
  },

  // ---- mDNS path (Android / devtools only; iOS blocks mDNS) ----

  on_mdns_toggle() {
    if (this.data.mdns_scanning) {
      this.stop_mdns();
      this.setData({ mdns_scanning: false });
      return;
    }
    this.start_mdns();
  },

  start_mdns() {
    if (!mdns_supported()) {
      this.setData({ status: "iOS 微信不支持 mDNS,请用扫码或手动输入" });
      return;
    }
    this.stop_mdns();
    this.setData({ mdns_scanning: true, mdns_rows: [], status: "正在搜索局域网…" });
    wx.startLocalServiceDiscovery({
      serviceType: "_qcopy._tcp.local.",
      success: () => {
        wx.onLocalServiceFound((res) => {
          const coords = mdns_to_coords(res);
          if (!coords) return;
          const label = res.serviceName || coords.host;
          const rows = this.data.mdns_rows.filter(
            (r) => !(r.host === coords.host && r.port === coords.port),
          );
          this.setData({ mdns_rows: [...rows, { label, ...coords }] });
        });
        wx.onLocalServiceDiscoveryStop(() => this.setData({ mdns_scanning: false }));
        setTimeout(() => this.setData({ mdns_scanning: false }), 30_000);
      },
      fail: (res) => {
        this.setData({ mdns_scanning: false });
        this.setData({ status: `mDNS 不可用:${res.errMsg}` });
      },
    });
  },

  stop_mdns() {
    try {
      wx.stopLocalServiceDiscovery({});
      wx.offLocalServiceFound(() => {});
    } catch {
      // not started
    }
  },

  on_pick_mdns(e: WechatMiniprogram.Touch) {
    const idx = Number(e.currentTarget.dataset.index);
    const row = this.data.mdns_rows[idx];
    if (row) this.setData({ manual_addr: `${row.host}:${row.port}` });
  },

  // ---- pairing action ----

  async on_pair() {
    if (this.data.busy) return;
    const coords = validate_host_port(this.data.manual_addr);
    const code = this.data.pair_code.trim();
    if (!coords) {
      this.setData({ status: "请输入合法的 IP:端口" });
      return;
    }
    if (code.length !== 8) {
      this.setData({ status: "请输入 8 位配对码(桌面端/仪表板生成)" });
      return;
    }
    this.setData({ busy: true, status: "配对中…" });
    try {
      const state = await pair_with_code({
        host: coords.host,
        port: coords.port,
        pair_code: code,
        device_name: this.data.device_name || "微信小程序",
      });
      this.setData({
        existing: state,
        busy: false,
        status: `配对成功(${state.device_id.slice(0, 8)}…)`,
      });
      wx.showToast({ title: "配对成功", icon: "success" });
    } catch (e) {
      this.setData({ busy: false, status: `配对失败:${(e as Error).message}` });
    }
  },

  on_unpair() {
    wx.showModal({
      title: "解除配对",
      content: "将删除本机设备身份,需要重新配对。",
      success: (res) => {
        if (res.confirm) {
          clear_pairing();
          this.setData({ existing: null, status: "" });
        }
      },
    });
  },
});
