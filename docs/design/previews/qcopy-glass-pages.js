/* QCopy · 液态玻璃预览 · 页面内容与外壳
 * 同一套页面内容（语义 DOM），三种外壳/材质由版本配置 + qcopy-glass-kit.css 决定。
 * 文案、枚举、导航目的地均取自现有实现（见 docs/design 盘点），不新造概念。
 */
(function () {
  'use strict';
  var C = window.QGlassCore;
  var CFG = null, S = null, frame = null, prevPg = 'chat';

  /* ---------- 图标（描边风格，对齐 Material 线性图标观感） ---------- */
  var I = {
    search: '<circle cx="11" cy="11" r="7"/><path d="M20 20l-4.3-4.3"/>',
    chat: '<path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/>',
    folder: '<path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/>',
    star: '<path d="M12 2l3.09 6.26L22 9.27l-5 4.87L18.18 21 12 17.77 5.82 21 7 14.14l-5-4.87 6.91-1.01z"/>',
    upload: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="M17 8l-5-5-5 5M12 3v12"/>',
    settings: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    up: '<path d="M12 19V5M5 12l7-7 7 7"/>',
    file: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6"/>',
    image: '<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8.5" cy="8.5" r="1.5"/><path d="M21 15l-5-5L5 21"/>',
    text: '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6M16 13H8M16 17H8"/>',
    box: '<path d="M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16z"/><path d="M3.27 6.96L12 12.01l8.73-5.05M12 22.08V12"/>',
    check: '<path d="M20 6L9 17l-5-5"/>',
    warn: '<path d="M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z"/><path d="M12 9v4M12 17h.01"/>',
    x: '<path d="M18 6L6 18M6 6l12 12"/>',
    left: '<path d="M15 18l-6-6 6-6"/>',
    right: '<path d="M9 18l6-6-6-6"/>',
    more: '<circle cx="5" cy="12" r="1.3" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.3" fill="currentColor" stroke="none"/><circle cx="19" cy="12" r="1.3" fill="currentColor" stroke="none"/>',
    copy: '<rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
    trash: '<path d="M3 6h18M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6m3 0V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>',
    refresh: '<path d="M23 4v6h-6M1 20v-6h6"/><path d="M3.51 9a9 9 0 0 1 14.85-3.36L23 10M1 14l4.64 4.36A9 9 0 0 0 20.49 15"/>',
    link: '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>',
    monitor: '<rect x="2" y="3" width="20" height="14" rx="2"/><path d="M8 21h8M12 17v4"/>',
    power: '<path d="M18.36 6.64a9 9 0 1 1-12.73 0M12 2v10"/>',
    bell: '<path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9M13.73 21a2 2 0 0 1-3.46 0"/>',
    globe: '<circle cx="12" cy="12" r="10"/><path d="M2 12h20M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/>',
    shield: '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>',
    grid: '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><rect x="14" y="14" width="7" height="7" rx="1"/>',
    list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
    download: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3"/>',
    share: '<path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8M16 6l-4-4-4 4M12 2v13"/>',
    term: '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M9 9l2 3-2 3M13 15h3"/>',
    sort: '<path d="M8 4v16M4 8l4-4 4 4M16 20V4M12 16l4 4 4-4"/>',
    min: '<path d="M5 12h14"/>',
    max: '<rect x="5" y="5" width="14" height="14" rx="1.5"/>',
    spark: '<path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z"/>',
    open: '<path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6M15 3h6v6M10 14L21 3"/>',
    layers: '<path d="M12 2l10 5.5L12 13 2 7.5zM2 12.5L12 18l10-5.5M2 17l10 5.5L22 17"/>',
    pin: '<path d="M12 17v5M9 3h6l-1 7 3 3H7l3-3z"/>',
    key: '<rect x="3" y="6" width="18" height="12" rx="2"/><path d="M7 12h.01M11 12h.01M15 12h.01"/>',
    camera: '<path d="M23 19a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4l2-3h6l2 3h4a2 2 0 0 1 2 2zM12 17a4 4 0 1 0 0-8 4 4 0 0 0 0 8z"/>',
    qr: '<rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/><path d="M14 14h3v3h-3zM18 18h3v3h-3zM14 20h1M20 14h1"/>',
    hash: '<path d="M4 9h16M4 15h16M10 3L8 21M16 3l-2 18"/>',
    phone: '<rect x="5" y="2" width="14" height="20" rx="2.5"/><path d="M12 18h.01"/>'
  };
  function ic(n, s) {
    s = s || 18;
    return '<svg class="ic" width="' + s + '" height="' + s + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + (I[n] || '') + '</svg>';
  }
  function kbd(t) { return '<kbd>' + t + '</kbd>'; }
  function dot(s) { return '<i class="dot ' + (s || 'on') + '"></i>'; }
  function sw(on) { return '<button class="sw' + (on ? ' on' : '') + '" aria-pressed="' + !!on + '"><i></i></button>'; }
  function mono(t) { return '<span class="mono">' + t + '</span>'; }
  function tk(kind, size) {
    var m = { doc: 'file', img: 'image', txt: 'text', arc: 'box', oth: 'file' };
    size = size || 28;
    return '<span class="tk ' + kind + '" style="width:' + size + 'px;height:' + size + 'px">' + ic(m[kind] || 'file', Math.round(size * 0.55)) + '</span>';
  }
  function mark(size) {
    return '<svg class="mark" width="' + (size || 24) + '" height="' + (size || 24) + '" viewBox="0 0 28 28" aria-hidden="true">' +
      '<rect x="2" y="3" width="18" height="18" rx="5.5" fill="#2563EB" transform="rotate(-10 11 12)"/>' +
      '<rect x="8" y="7" width="18" height="18" rx="5.5" fill="#1D4ED8" transform="rotate(9 17 16)" opacity=".92"/>' +
      '<path d="M12.6 16.2l2.6 2.6 4.4-5.4" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  }
  /* 折射档位：[最大位移 px, 边缘带宽度 px, 曲线幂]。位移越大弯折越明显。 */
  var LZ = { dock: [46, 44, 1.45], bar: [46, 40, 1.45], circ: [36, 30, 1.5], pill: [30, 24, 1.6], prev: [70, 64, 1.5],
    strip: [96, 96, 1.4], panel: [76, 74, 1.5], pop: [20, 16, 1.5], win: [18, 14, 2], sheet: [130, 140, 1.35], orb: [22, 8, 1.5] };
  function L(kind, mode) {
    var z = LZ[kind] || kind;
    /* m = 版本折射倍率；relens 按元素尺寸对它加权（小件不吃满倍率）。 */
    var o = { D: +(z[0] * CFG.lensMul).toFixed(1), m: CFG.lensMul, band: z[1], pow: z[2] };
    if (mode) o.mode = mode;
    /* 属性值用双引号包裹，JSON 里的引号必须转义，否则属性被截断。 */
    return JSON.stringify(o).replace(/"/g, '&quot;');
  }
  function winbtns() {
    return '<div class="winbtns"><button class="wb" title="最小化">' + ic('min', 13) + '</button><button class="wb" title="最大化">' + ic('max', 11) + '</button><button class="wb close" title="关闭（最小化到托盘）">' + ic('x', 13) + '</button></div>';
  }
  function hubpill() {
    return '<span class="hubpill">' + dot('on') + '已连接 <span class="mono">192.168.50.201</span></span>';
  }

  var NAV = [
    { id: 'chat', t: '聊天', n: 'chat' },
    { id: 'files', t: '文件', n: 'folder' },
    { id: 'fav', t: '已收藏', n: 'star' },
    { id: 'queue', t: '传输队列', n: 'upload' }
  ];
  var TITLE = { chat: '聊天', files: '文件', fav: '已收藏', queue: '传输队列', settings: '设置', search: '聊天', overlays: '聊天', viewer: '聊天' };
  var FOCUS = { strip: 1, pairing: 1, onboarding: 1, revoked: 1, viewer: 1, lab: 1 };

  /* ---------- 页面内容 ---------- */
  var FILES = [
    ['品牌规范-v3.pdf', 'doc', '文档', '2.1 MB', '10:31', 'MacBook Pro'],
    ['截屏 2026-12-13 10.15.png', 'img', '图片', '1.8 MB', '10:15', '手机'],
    ['Q3-财务汇总.xlsx', 'doc', '文档', '2.4 MB', '09:47', 'MacBook Pro'],
    ['设计稿-v7.fig', 'oth', '文件', '18.2 MB', '昨天', 'MacBook Pro'],
    ['项目源码.zip', 'arc', '压缩包', '48.6 MB', '昨天', '本机'],
    ['会议录音-1211.m4a', 'oth', '文件', '36.5 MB', '昨天', '手机'],
    ['合同模板.docx', 'doc', '文档', '86 KB', '12-11', 'MacBook Pro'],
    ['产品路线图.png', 'img', '图片', '3.2 MB', '12-10', '本机'],
    ['接口约定.md', 'txt', '文本', '4 KB', '12-10', 'MacBook Pro'],
    ['会议纪要-1209.txt', 'txt', '文本', '12 KB', '12-09', '手机']
  ];
  /* 已收藏页复用文件页的表格与预览窗，只是范围限定为已收藏（文本 / 图片 / 文件混排）。 */
  var FAVS = [
    ['周会纪要要点', 'txt', '文本', '312 B', '10:42', 'MacBook Pro'],
    ['截屏 2026-12-13 10.15.png', 'img', '图片', '1.8 MB', '10:15', '手机'],
    ['品牌规范-v3.pdf', 'doc', '文档', '2.1 MB', '10:31', 'MacBook Pro'],
    ['交互规格链接', 'txt', '文本', '48 B', '10:02', '本机'],
    ['产品路线图.png', 'img', '图片', '3.2 MB', '12-10', '手机'],
    ['会议纪要-1209.txt', 'txt', '文本', '12 KB', '12-09', 'MacBook Pro'],
    ['项目源码.zip', 'arc', '压缩包', '48.6 MB', '昨天', '本机'],
    ['设计稿-v7.fig', 'oth', '文件', '18.2 MB', '昨天', 'MacBook Pro']
  ];

  function chatStage(dev) {
    var filebub = function (name, size, kind) {
      return '<div class="filebub">' + tk(kind, 34) + '<div><b>' + name + '</b><span>' + size + ' · <em class="vf">' + ic('check', 11) + '已校验</em></span></div><button class="ibtn">' + ic('more', 16) + '</button></div>';
    };
    return '<div class="chat scr">' +
      '<div class="missed">' + ic('warn', 14) + '<span>有 2 个文件等待确认后才会上传</span><button class="lnk" data-nav="queue">前往传输队列</button></div>' +
      '<div class="daysep"><span>今天</span></div>' +
      '<div class="msg in"><span class="ava">MBP</span><div class="stk"><div class="bub">周一站会改到 10:30，记得带上 1.5 的验收清单。</div><div class="meta">MacBook Pro · 09:12</div></div></div>' +
      '<div class="msg in"><span class="ava">MBP</span><div class="stk">' + filebub('Q3-财务汇总.xlsx', '2.4 MB', 'doc') + '<div class="meta">MacBook Pro · 09:47</div></div></div>' +
      '<div class="msg out"><div class="stk"><div class="bub">交互规格第 4 节：<span class="url">example.com/spec#section-4</span>，液态玻璃部分从 4.2 开始。</div><div class="meta">本机 · 10:02</div></div></div>' +
      '<div class="msg in"><span class="ava">手机</span><div class="stk"><div class="imgbub"><span class="art"></span><span class="ibcap">截屏 2026-12-13 10.15.png · 1.8 MB</span></div><div class="meta">手机 · 10:15</div></div></div>' +
      '<div class="msg in pinned"><span class="ava">MBP</span><div class="stk"><div class="bub"><span class="pintag">' + ic('pin', 11) + '置顶</span>周会纪要要点：<br>1）1.5 版本周四冻结<br>2）同步上限默认 5 MB<br>3）设置页遗留 T-F 本周清理</div><div class="meta">MacBook Pro · 10:42</div></div></div>' +
      '<div class="msg out"><div class="stk"><div class="bub">收到，设置页的 PR 今天提。</div><div class="meta">本机 · 10:58 · ' + ic('check', 11) + '已同步</div></div></div>' +
      '<div class="sending"><span class="ring"></span><div><b>设计稿-v7.fig</b><span>18.2 MB · 哈希中</span></div><button class="ibtn" title="取消">' + ic('x', 14) + '</button></div>' +
      '</div>';
  }

  function filesRows(dev, fav) {
    return (fav ? FAVS : FILES).map(function (f, i) {
      var sel = i === (fav ? 0 : 1) ? ' on' : '';
      var star = fav ? '<i class="fstar" title="已收藏">' + ic('star', 14) + '</i>' : '';
      if (dev === 'mobile') {
        return '<div class="mrow' + sel + '">' + tk(f[1], 40) + '<div class="mmain"><b>' + f[0] + '</b><span>' + f[2] + ' · ' + f[3] + ' · ' + f[4] + '</span></div>' + star + (i === 2 ? '<em class="badge dl">' + ic('download', 11) + '下载中</em>' : '') + '</div>';
      }
      return '<tr class="frow' + sel + '"><td><span class="c1">' + tk(f[1], 22) + '<span class="fname">' + f[0] + '</span>' + star + '</span></td><td>' + f[2] + '</td><td class="mono">' + f[3] + '</td><td>' + f[4] + '</td></tr>';
    }).join('');
  }

  function filesStage(dev, fav) {
    var tip = fav ? '8 项 · 已选 1 项（312 B）' : '146 项 · 已选 1 项（1.8 MB）';
    if (dev === 'mobile') {
      return '<div class="fpg"><div class="flist scr">' +
        '<div class="mtool"><span class="chips"><span class="chip on">' + (fav ? '全部 8' : '全部内容') + '</span><span class="chip">图片</span><span class="chip">文本</span><span class="chip">文件</span></span></div>' +
        filesRows('mobile', fav) + '</div></div>';
    }
    return '<div class="fpg has-prev"><div class="fscroll scr"><table class="ftable"><thead><tr><th>名称</th><th>类型</th><th>大小</th><th>时间</th></tr></thead><tbody>' + filesRows('desktop', fav) +
      '</tbody></table></div>' +
      '<div class="fstatus"><span>' + tip + '</span><span class="keys">' + kbd('↑↓') + ' 移动 · ' + kbd('Enter') + ' 复制 · 双击打开</span></div></div>';
  }

  function previewFloat(fav) {
    var body;
    if (fav) {
      /* 选中项是文本剪藏：预览窗显示正文。 */
      body = '<div class="pv-head"><b>周会纪要要点</b><button class="ibtn">' + ic('more', 16) + '</button><button class="ibtn" title="关闭预览">' + ic('x', 15) + '</button></div>' +
        '<div class="pv-canvas"><div class="pv-text"><p>周会纪要要点：</p><p>1）1.5 版本周四冻结</p><p>2）同步上限默认 5 MB</p><p>3）设置页遗留 T-F 本周清理</p></div></div>' +
        '<dl class="pv-meta"><dt>类型</dt><dd>文本 · 312 字符</dd><dt>来源</dt><dd>MacBook Pro · 今天 10:42</dd><dt>收藏</dt><dd><span class="favtag">' + ic('star', 12) + '已收藏</span></dd></dl>' +
        '<div class="pv-actions"><button class="btn primary">复制到剪贴板</button><button class="btn">' + ic('share', 14) + '隔空分享</button><button class="btn">' + ic('star', 14) + '取消收藏</button></div>';
    } else {
      body = '<div class="pv-head"><b>截屏 2026-12-13 10.15.png</b><button class="ibtn">' + ic('more', 16) + '</button><button class="ibtn" title="关闭预览">' + ic('x', 15) + '</button></div>' +
        '<div class="pv-canvas"><span class="art big"></span><button class="pv-nav l">' + ic('left', 16) + '</button><button class="pv-nav r">' + ic('right', 16) + '</button></div>' +
        '<dl class="pv-meta"><dt>类型</dt><dd>图片 · PNG · 2860 × 1620</dd><dt>大小</dt><dd>1.8 MB</dd><dt>来源</dt><dd>手机 · 今天 10:15</dd><dt>校验</dt><dd><span class="chip ok">' + ic('check', 11) + '已校验</span></dd></dl>' +
        '<div class="pv-actions"><button class="btn primary">复制到剪贴板</button><button class="btn">' + ic('open', 14) + '打开</button><button class="btn">' + ic('download', 14) + '另存为</button></div>';
    }
    return '<aside class="g prev" data-lens="' + L('prev') + '">' + body + '</aside>';
  }

  function queueStage() {
    var row = function (tone, kind, name, meta, acts) {
      return '<div class="qrow ' + tone + '"><i class="qbar"></i>' + tk(kind, 38) + '<div class="qmain"><b>' + name + '</b><span>' + meta + '</span></div><div class="qacts">' + acts + '</div></div>';
    };
    return '<div class="qpg scr">' +
      '<div class="qhead"><h2>待确认 <em>2</em></h2><div><button class="btn sm">全部确认</button><button class="btn sm">全部忽略</button></div></div>' +
      row('warn', 'oth', '设计稿-v7.fig', '18.2 MB · 超过同步上限 5 MB，等待确认', '<button class="btn sm primary">确认上传</button><button class="btn sm">忽略</button>') +
      row('warn', 'arc', '产品演示.mp4', '142 MB · 超过同步上限 5 MB，等待确认', '<button class="btn sm primary">确认上传</button><button class="btn sm">忽略</button>') +
      '<div class="qhead"><h2 class="act">上传中与排队 <em>2</em></h2></div>' +
      row('act', 'doc', '品牌规范-v3.pdf', '2.1 MB · 上传中', '<span class="dpro"><i style="width:62%"></i></span><em class="pct">62%</em>') +
      row('act dim', 'doc', 'Q3-财务汇总.xlsx', '2.4 MB · 排队 · 哈希完成', '<button class="ibtn" title="取消">' + ic('x', 14) + '</button>') +
      '<div class="qhead"><h2 class="bad">失败 <em>1</em></h2></div>' +
      row('bad', 'doc', '合同模板.docx', '源文件已移动或被删除，无法上传', '<button class="btn sm">重试</button><button class="btn sm">移除</button>') +
      '<p class="qnote">' + ic('hash', 13) + '超过同步上限（5 MB）的文件需要确认后才会上传到中枢。</p></div>';
  }

  function settingsStage(dev) {
    var mob = dev === 'mobile';
    var o = ['跟随系统', '浅色', '深色'], p = ['跟随系统', '中文', 'English'];
    var seg3 = function (opts, idx) {
      return '<div class="seg3">' + opts.map(function (t, i) { return '<span class="' + (i === idx ? 'on' : '') + '">' + t + '</span>'; }).join('') + '</div>';
    };
    return '<div class="spg scr' + (mob ? ' mob' : '') + '">' +
      '<section class="sg" data-anc="conn"><h2>' + ic('link', 16) + '连接</h2><div class="scard">' +
      '<div class="sband"><span class="st">' + dot('on') + '已连接</span><span class="mono addr">192.168.50.201:9443</span><span class="sband-a"><span class="probe">' + ic('check', 11) + '42 ms</span><button class="btn sm">测试连接</button></span></div>' +
      '<div class="srow"><label>中枢地址</label><div class="field">192.168.50.201:9443</div></div>' +
      '<div class="srow"><label>设备 ID</label>' + mono('d-6b20 4fd7-0003') + '</div>' +
      '<div class="srow"><label>当前信任指纹</label>' + mono('3F9C A1E7 B24D 8C60') + '</div>' +
      '<div class="srow"><label>配对</label><div class="btns"><button class="btn sm">重新配对</button><button class="btn sm">开始配对</button></div></div>' +
      '</div></section>' +
      '<section class="sg" data-anc="pref"><h2>' + ic('spark', 16) + '偏好</h2><div class="scard">' +
      (mob ? '<div class="srow"><label>通知</label><div class="ssub">收到新内容时提示</div>' + sw(true) + '</div>' : '') +
      '<div class="srow"><label>外观</label>' + seg3(o, 1) + '</div>' +
      '<div class="srow"><label>语言</label>' + seg3(p, 0) + '</div>' +
      '</div></section>' +
      '<section class="sg" data-anc="desk"><h2>' + ic('monitor', 16) + (mob ? '小组件' : '桌面') + '</h2><div class="scard">' +
      (mob ?
        '<div class="srow"><label>列表小组件</label><span class="ssub">4 × 2</span><button class="btn sm">添加到桌面</button></div><div class="srow"><label>混合小组件</label><span class="ssub">4 × 3</span><button class="btn sm">添加到桌面</button></div>' :
        '<div class="srow"><label>开机自启</label>' + sw(true) + '</div>' +
        '<div class="srow"><label>点击关闭时最小化到托盘</label>' + sw(true) + '</div>' +
        '<div class="srow wrap"><label>文件同步限制</label><div class="ssub">超过上限的文件需确认后才上传</div><div class="pills"><span class="chip">2 MB</span><span class="chip on">5 MB</span><span class="chip">10 MB</span><span class="chip">20 MB</span><span class="chip">自定义 <input value="8"></span></div></div>' +
        '<div class="srow"><label>超限时显示横幅</label>' + sw(true) + '</div>' +
        '<div class="srow"><label>唤起历史浮窗</label><span class="kcaps">' + kbd('Ctrl') + kbd('K') + '</span></div>' +
        '<div class="srow"><label>搜索剪贴板</label><span class="kcaps">' + kbd('Ctrl') + kbd('F') + '</span></div>') +
      '</div></section>' +
      '<section class="sg" data-anc="about"><h2>' + ic('term', 16) + '关于</h2><div class="scard">' +
      '<div class="srow"><label>版本</label><span>1.5.0 <span class="ssub">(202612120)</span></span></div>' +
      '<div class="srow"><label>中枢版本</label>' + mono('0.1.12') + '</div>' +
      '<div class="srow"><label>终端</label><span>MacBook Pro · 手机 · 本机</span></div>' +
      '</div></section></div>';
  }

  function anchorsHtml(mob) {
    return '<div class="seg anchors"><span class="sel g2"></span>' +
      '<button data-anc="conn" class="on">' + (mob ? '' : ic('link', 14)) + '连接<i class="dot on"></i></button>' +
      '<button data-anc="pref">' + (mob ? '' : ic('spark', 14)) + '偏好</button>' +
      '<button data-anc="desk">' + (mob ? '' : ic('monitor', 14)) + (mob ? '小组件' : '桌面') + '</button>' +
      '<button data-anc="about">' + (mob ? '' : ic('term', 14)) + '关于</button></div>';
  }

  function stripFloat() {
    var card = function (kind, title, lines, foot, on, size) {
      return '<div class="scard2' + (on ? ' on' : '') + '"><i class="tkb ' + kind + '"></i><div class="sc2-b">' + tk(kind, 20) + '<b>' + title + '</b><p>' + lines + '</p></div><div class="sc2-f"><span>' + foot + '</span><span class="mono">' + size + '</span></div></div>';
    };
    var art = '<div class="scard2 img"><i class="tkb img"></i><div class="sc2-b"><span class="art wide"></span></div><div class="sc2-f"><span>截屏 2026-12-13 10.15.png</span><span class="mono">1.8 MB</span></div></div>';
    return '<div class="g strip" data-lens="' + L('strip') + '">' +
      '<div class="strip-top"><div class="g2 sfield">' + ic('search', 16) + '<span>搜索剪贴板…</span></div><span class="strip-hint">置顶 · 今天 · 近期</span><span class="strip-ws">来自所有终端</span></div>' +
      '<div class="scards">' + card('txt', '周会纪要要点', '1）1.5 版本周四冻结<br>2）同步上限默认 5 MB<br>3）设置页遗留 T-F 本周清理', 'MacBook Pro · 10:42', true, '312 B') + art +
      card('doc', 'Q3-财务汇总.xlsx', '文档 · 已校验<br>来源：MacBook Pro', 'MacBook Pro · 09:47', false, '2.4 MB') +
      card('txt', '交互规格第 4 节', '液态玻璃部分从 4.2 开始，先出三版 HTML 预览评审。', '本机 · 10:02', false, '96 B') +
      card('arc', '项目源码.zip', '压缩包 · 48.6 MB', '本机 · 昨天', false, '48.6 MB') +
      card('txt', '接口约定', 'POST /api/clips 上行，hub 统一转发；仅局域网。', 'MacBook Pro · 12-10', false, '4 KB') + '</div>' +
      '<div class="strip-keys"><span>' + kbd('←') + kbd('→') + ' 移动</span><span>' + kbd('Enter') + ' 粘贴到前台应用</span><span>' + kbd('Ctrl') + kbd('Enter') + ' 转发</span><span>' + kbd('Del') + ' 删除</span><span>' + kbd('Esc') + ' 关闭</span></div></div>';
  }

  function searchFloat(dev) {
    var it = function (kind, title, meta, on) {
      return '<div class="sp-it' + (on ? ' on' : '') + '">' + tk(kind, 32) + '<div><b>' + title + '</b><span>' + meta + '</span></div><span class="sp-key">' + (on ? kbd('Enter') : '') + '</span></div>';
    };
    return '<div class="g sp' + (dev === 'mobile' ? ' mob' : '') + '" data-lens="' + L('panel') + '">' +
      '<div class="sp-field">' + ic('search', 18) + '<span class="sp-q">纪要<i class="caret"></i></span><span class="sp-cnt mono">3 条结果</span>' + kbd('Esc') + '</div>' +
      '<div class="sp-body">' +
      '<div class="sp-grp">置顶</div>' + it('txt', '周会纪要要点', 'MacBook Pro · 今天 10:42', true) +
      '<div class="sp-grp">近期</div>' + it('txt', '会议纪要-1209.txt', '12 KB · 12-09 · 手机') + it('doc', '周会决议-1202.docx', '96 KB · 12-02 · MacBook Pro') +
      '</div>' +
      '<div class="sp-foot">' + kbd('↑') + kbd('↓') + ' 选择 · ' + kbd('Enter') + ' 复制到剪贴板</div></div>';
  }

  function pairingFloat(dev) {
    var steps = ['发现中枢', '输入地址', '核对指纹', '完成配对'];
    var fp = ['3F9C', 'A1E7', 'B24D', '8C60'].map(function (h) { return '<span class="fpblk mono">' + h + '</span>'; }).join('');
    return '<div class="g guide' + (dev === 'mobile' ? ' mob' : '') + '" data-lens="' + L('panel') + '">' +
      '<div class="gd-bar">' + mark(22) + '<b>配对向导</b><span class="grow"></span><span class="ssub">Esc 关闭</span><button class="ibtn">' + ic('x', 15) + '</button></div>' +
      '<div class="gd-steps">' + steps.map(function (t, i) { return '<div class="gstep' + (i < 1 ? ' done' : '') + (i === 1 ? ' cur' : '') + '"><i>' + (i < 1 ? ic('check', 13) : '<b>' + (i + 1) + '</b>') + '</i><span>' + t + '</span></div>'; }).join('') + '</div>' +
      '<div class="gd-body">' +
      '<div class="gpane" data-pane="0"><div class="sk"><i></i><i></i><i></i></div><div class="hubcard">' + tk('oth', 40) + '<div><b>NAS-9F3A</b><span class="mono">192.168.50.201:9443</span></div><span class="chip ok">' + ic('check', 11) + '可连接</span></div><p class="hint">未发现中枢？确认它与本机在同一局域网，且中枢服务正在运行。</p></div>' +
      '<div class="gpane on" data-pane="1"><label class="fl">中枢地址</label><div class="gfield">' + mono('192.168.50.201:9443') + '<button class="lnk">粘贴</button></div><label class="fl">配对码 <span class="ssub">在中枢屏幕上查看</span></label><div class="gfield">' + mono('4821 9077') + '</div><p class="hint">' + ic('link', 12) + '也可以直接粘贴带配对码的链接，会自动拆分。</p></div>' +
      '<div class="gpane" data-pane="2"><p class="fl">逐段比对中枢屏幕上的指纹</p><div class="fprow">' + fp + '<button class="ibtn" title="复制指纹">' + ic('copy', 15) + '</button></div><div class="fact">' + mono('192.168.50.201:9443') + ' · 中枢版本 ' + mono('0.1.12') + '</div><p class="hint">' + ic('warn', 12) + '指纹不一致请勿继续，可能是中间人。</p></div>' +
      '<div class="gpane" data-pane="3"><div class="okcard">' + ic('check', 22) + '<div><b>配对完成</b><span>已信任中枢 NAS-9F3A</span></div></div><div class="fact">端点 ' + mono('192.168.50.201:9443') + '<br>指纹 ' + mono('3F9C A1E7 B24D 8C60') + '</div></div>' +
      '</div>' +
      '<div class="gd-actions"><button class="btn" data-step="-1">上一步</button><span class="grow"></span><button class="btn primary" data-step="1">下一步</button></div></div>';
  }

  var ONB = [
    ['一处复制，处处粘贴', '文字、图片、文件，通过你自己的中枢在设备之间流转。'],
    ['中枢在你手里', '只走局域网。数据不经过任何第三方服务器。'],
    ['扫一下就配对', '用手机扫中枢二维码，或手动输入地址。'],
    ['准备好了', '所有内容都会上传到中枢，由中枢统一转发。']
  ];
  function onboardingStage(dev) {
    return '<div class="onb">' +
      '<div class="onb-art"><span class="dev d1">' + ic('term', 26) + '</span><span class="dash"></span><span class="dev hub">' + mark(26) + '</span><span class="dash"></span><span class="dev d2">' + ic(dev === 'mobile' ? 'phone' : 'monitor', 26) + '</span></div>' +
      ONB.map(function (s, i) { return '<div class="slide' + (i === 1 ? ' on' : '') + '" data-slide="' + i + '"><h2>' + s[0] + '</h2><p>' + s[1] + '</p></div>'; }).join('') +
      '</div>';
  }
  function onboardingFloat(dev) {
    return '<div class="g onb-bar' + (dev === 'mobile' ? ' mob' : '') + '" data-lens="' + L('dock') + '">' +
      '<button class="btn primary">' + ic('qr', 15) + '扫描配对</button>' +
      '<div class="pdots">' + ONB.map(function (s, i) { return '<i class="' + (i === 1 ? 'on' : '') + '" data-slide="' + i + '"></i>'; }).join('') + '</div>' +
      '<button class="btn">手动输入</button></div>';
  }

  function revokedFloat(dev) {
    return '<div class="g revoked' + (dev === 'mobile' ? ' mob' : '') + '" data-lens="' + L('panel') + '">' +
      '<span class="bigico bad">' + ic('shield', 30) + '</span><h2>此设备已被中枢移除</h2>' +
      '<p>中枢不再信任这台设备。重试前，请确认中枢的设备列表里仍然保留它；或者清除本地信任后重新配对。</p>' +
      '<div class="btns"><button class="btn">重试连接</button><button class="btn primary">重新配对</button></div></div>';
  }

  function viewerFloat() {
    return '<div class="vw-top"><span class="g vwpill" data-lens="' + L('pill') + '">' + mono('截屏 2026-12-13 10.15.png') + '</span><span class="grow"></span><button class="g vcirc" data-lens="' + L('pill') + '" title="关闭">' + ic('x', 17) + '</button></div>' +
      '<button class="g vcirc nav l" data-lens="' + L('circ') + '">' + ic('left', 18) + '</button>' +
      '<button class="g vcirc nav r" data-lens="' + L('circ') + '">' + ic('right', 18) + '</button>' +
      '<span class="g vwcount" data-lens="' + L('pill') + '">2 / 12</span>';
  }

  function overlaysFloat() {
    return '<div class="g menu" data-lens="' + L('pop') + '">' +
      ['打开', '隔空分享', '下载', '置顶', '复制到剪贴板'].map(function (t) { return '<button>' + ic(t === '打开' ? 'open' : t === '隔空分享' ? 'share' : t === '下载' ? 'download' : t === '置顶' ? 'star' : 'copy', 15) + t + '</button>'; }).join('') +
      '<i class="msep"></i><button class="danger">' + ic('trash', 15) + '删除</button></div>' +
      '<div class="g capban" data-lens="' + L('pop') + '"><i class="lead"></i>' + tk('arc', 34) + '<div><b>捕获到文件</b><span>产品演示.mp4 · 142 MB</span></div><div class="btns"><button class="btn sm primary">前往确认</button><button class="btn sm">稍后</button></div></div>' +
      '<div class="g toast" data-lens="' + L('pop') + '">' + ic('trash', 15) + '已删除 1 条<span class="grow"></span><button class="lnk">撤销</button></div>';
  }

  function shareFloat() {
    var a = function (n, t) { return '<button class="sh-act">' + ic(n, 22) + '<span>' + t + '</span></button>'; };
    return '<div class="g sheet-b" data-lens="' + L('prev') + '"><i class="grab"></i><h3>发送到中枢</h3>' +
      '<div class="sh-grid">' + a('file', '文件') + a('image', '图片') + a('text', '文本') + a('camera', '拍照') + '</div>' +
      '<div class="sh-recent"><span class="ssub">最近</span>' + tk('img', 30) + '<b>截屏 2026-12-13 10.15.png</b><span class="mono">1.8 MB</span></div></div>';
  }

  /* 材质样张：条纹测试图上摆玻璃样件，折射弯折一眼可见。 */
  function labStage() {
    var line = '';
    for (var i = 0; i < 9; i++) line += '<p>液态玻璃 Liquid Glass · 0123456789 · 中枢地址 192.168.50.201:9443</p>';
    return '<div class="lab"><div class="lab-stripes"></div><div class="lab-text">' + line + '</div></div>';
  }
  function labFloat() {
    return '<div class="lab-grid">' +
      '<div class="g spec cap" data-lens="' + L('bar') + '">' + ic('chat', 20) + '胶囊 · 标签栏 / 输入舱</div>' +
      '<div class="g spec circ" data-lens="' + L('circ') + '" title="圆钮">' + ic('search', 26) + '</div>' +
      '<div class="g spec tint" data-lens="' + L('bar') + '">' + ic('up', 18) + '染色 · 主操作</div>' +
      '<div class="g spec card" data-lens="' + L('panel') + '"><h3>玻璃面板</h3><p>面板中心的文字要清楚可读，靠的是向内收缩的深磨砂层；边缘一圈保持通透，背后的条纹和文字在这里被弯折、放大。</p><div class="btns"><span class="chip on">全部</span><span class="chip">文本</span><button class="btn sm primary">复制到剪贴板</button></div></div>' +
      '</div>';
  }

  /* ---------- 外壳部件 ---------- */
  function navBtn(n, cls) {
    var badge = n.id === 'queue' ? '<em class="nb">2</em>' : '';
    return '<button class="nbtn' + (n.id === S.pg || (n.id === 'chat' && S.pg === 'search') ? ' on' : '') + (cls ? ' ' + cls : '') + '" data-nav="' + n.id + '" data-label="' + n.t + '">' + ic(n.n, 21) + badge + '</button>';
  }
  function dock() {
    return '<nav class="g dock" data-lens="' + L('dock') + '"><div class="dock-in">' +
      '<div class="brand">' + mark(26) + dot('on') + '</div>' +
      '<button class="nbtn" data-act="search" data-label="搜索剪贴板 · Ctrl F">' + ic('search', 20) + '</button>' +
      '<i class="dsep"></i>' + NAV.map(function (n) { return navBtn(n); }).join('') +
      '<span class="grow"></span>' + navBtn({ id: 'settings', t: '设置', n: 'settings' }) + '</div><span class="sel g2"></span></nav>';
  }
  function orb() {
    return '<button class="g orb" data-lens="' + L('orb', 'lens') + '" title="中枢 NAS-9F3A · 已连接"><i class="dot on"></i></button>';
  }
  function tcapTools(pg) {
    var chips = function (on, list) { return '<span class="chips">' + list.map(function (t, i) { return '<span class="chip' + (i === on ? ' on' : '') + '">' + t + '</span>'; }).join('') + '</span>'; };
    if (pg === 'chat' || pg === 'search' || pg === 'overlays') return hubpill() + chips(0, ['全部', '文本', '图片', '文件']);
    if (pg === 'files' || pg === 'fav') return chips(0, pg === 'fav' ? ['全部 8', '图片 2', '文本 3', '文件 3'] : ['全部内容 146', '图片 36', '文本 92', '文件 18']) +
      '<button class="ibtn" title="排序">' + ic('sort', 16) + '</button><span class="vseg"><button class="on">' + ic('list', 15) + '</button><button>' + ic('grid', 15) + '</button></span>';
    if (pg === 'queue') return chips(0, ['全部', '待确认 2', '上传中与排队 2', '失败 1']);
    if (pg === 'settings') return anchorsHtml(false);
    return '';
  }
  function tcap() {
    var pg = S.pg;
    return '<div class="g tcap" data-lens="' + L('bar') + '">' +
      '<h1>' + (TITLE[pg] || '') + '</h1><div class="tc-tools">' + tcapTools(pg) + '</div><span class="grow"></span>' +
      '<div class="g2 tsearch" data-act="search">' + ic('search', 15) + '<span>搜索剪贴板</span>' + kbd('Ctrl F') + '</div>' + winbtns() + '</div>';
  }
  function composerDesk() {
    return '<div class="g composer desk" data-lens="' + L('bar') + '"><button class="ibtn round" title="添加文件">' + ic('plus', 18) + '</button>' +
      '<div class="cfield">输入文字，<span class="ssub">Enter 发送到中枢</span></div><span class="cstat">' + dot('on') + '</span><button class="send" title="发送">' + ic('up', 18) + '</button></div>';
  }
  function mnav() {
    return '<div class="mnav">' + (CFG.orb ? orb() : '<span class="g hubpill top" data-lens="' + L('pill') + '">' + dot('on') + '已连接</span>') +
      '<span class="mtitle">' + (TITLE[S.pg] || '') + '</span><span class="grow"></span><button class="g mcirc" data-lens="' + L('circ') + '" data-act="search" title="搜索">' + ic('search', 20) + '</button></div>';
  }
  function mtab() {
    return '<div class="g tabbar" data-lens="' + L('bar') + '"><div class="tb-in">' + NAV.map(function (n) { return navBtn(n); }).join('') + '</div><span class="sel g2"></span></div>' +
      '<button class="g mcirc tbsearch" data-act="search" data-lens="' + L('bar') + '" title="搜索">' + ic('search', 20) + '</button>';
  }
  function composerMob() {
    return '<div class="g composer mob" data-lens="' + L('bar') + '"><button class="ibtn round" title="添加">' + ic('plus', 18) + '</button><div class="cfield">输入文字…</div><button class="send" title="发送">' + ic('up', 18) + '</button></div>';
  }

  function sidebar() {
    var item = function (id, n, t, extra) {
      return '<a class="sn' + (S.pg === id || (id === 'chat' && S.pg === 'search') ? ' on' : '') + '" data-nav="' + id + '">' + ic(n, 18) + '<span>' + t + '</span>' + (extra || '') + '</a>';
    };
    var showSub = S.pg === 'files' || S.pg === 'search';
    return '<aside class="side">' +
      '<div class="brandrow">' + mark(24) + '<b>QCopy</b>' + dot('on') + '<span class="grow"></span><button class="ibtn">' + ic('more', 16) + '</button></div>' +
      '<div class="g2 side-search" data-act="search">' + ic('search', 15) + '<span>搜索剪贴板</span>' + kbd('Ctrl F') + '</div>' +
      '<nav class="snav">' + item('chat', 'chat', '聊天') + item('files', 'folder', '文件', '<em class="cnt">146</em>') +
      (showSub ? '<div class="ssub"><a class="on">全部内容<em>146</em></a><a>图片<em>36</em></a><a>文本<em>92</em></a><a>文件<em>18</em></a></div>' : '') +
      item('fav', 'star', '已收藏', '<em class="cnt">8</em>') + item('queue', 'upload', '传输队列', '<em class="bdg">2</em>') + '</nav>' +
      '<span class="grow"></span>' +
      '<div class="paircard"><div class="pc-h"><b>中枢</b><span class="chip ok">' + ic('check', 11) + '已校验</span></div><div class="mono pc-name">NAS-9F3A.local</div>' +
      '<dl><dt>指纹</dt><dd class="mono">3F9C A1E7</dd><dt>中枢版本</dt><dd class="mono">0.1.12</dd><dt>终端数</dt><dd class="mono">—</dd></dl></div>' +
      item('settings', 'settings', '设置') +
      '<div class="syncrow">' + dot('on') + '同步已开启 · 2 在线 1 离线</div></aside>';
  }

  var BUILDERS = {
    chat: function (d) { return { stage: chatStage(d) }; },
    files: function (d) {
      return CFG.shell === 'sheet' ? { stage: filesStage(d) } : { stage: filesStage(d), float: d === 'mobile' ? '' : previewFloat() };
    },
    fav: function (d) {
      return CFG.shell === 'sheet' ? { stage: filesStage(d, true) } : { stage: filesStage(d, true), float: d === 'mobile' ? '' : previewFloat(true) };
    },
    queue: function () { return { stage: queueStage() }; },
    settings: function (d) {
      return { stage: settingsStage(d), float: CFG.shell === 'sheet' ? '' : (d === 'mobile' ? '<div class="g manchors" data-lens="' + L('pill') + '">' + anchorsHtml(true) + '</div>' : '') };
    },
    strip: function () { return { stage: '', float: stripFloat() }; },
    search: function (d) { return { stage: chatStage(d), float: searchFloat(d) }; },
    pairing: function (d) { return { stage: '', float: pairingFloat(d) }; },
    onboarding: function (d) { return { stage: onboardingStage(d), float: onboardingFloat(d) }; },
    revoked: function (d) { return { stage: '', float: revokedFloat(d) }; },
    viewer: function (d) { return { stage: '<div class="vwrap"><span class="art hero"></span></div>', float: viewerFloat() }; },
    overlays: function (d) { return { stage: chatStage(d), float: overlaysFloat() }; },
    share: function (d) { return { stage: chatStage(d), float: shareFloat() }; },
    lab: function () { return { stage: labStage(), float: labFloat() }; }
  };

  function floatShell(b) {
    var dev = S.dev, pg = S.pg, chrome = '';
    if (!FOCUS[pg]) chrome += dev === 'desktop' ? dock() + tcap() : mnav() + mtab();
    if (pg === 'pairing' || pg === 'onboarding' || pg === 'revoked' || pg === 'viewer') {
      chrome += dev === 'desktop' ? '<div class="g fwin" data-lens="' + L('win') + '">' + winbtns() + '</div>' : '';
    }
    if (pg === 'chat' || pg === 'overlays' || pg === 'share' || pg === 'search') {
      chrome += dev === 'desktop' ? composerDesk() : composerMob();
    }
    return '<canvas class="aurora"></canvas><div class="lens-scope" data-lens-scope><div class="stage" data-lens-stage><div class="pages">' + (b.stage || '') + '</div></div>' +
      '<div class="chrome">' + chrome + (b.float || '') + '</div></div>';
  }

  function sheetShell(b) {
    var dev = S.dev, pg = S.pg, focus = !!FOCUS[pg] && pg !== 'lab';
    var chrome = '';
    /* ⌘K 浮条是独立的屏幕级浮窗，不在这个窗口的面板里：三种外壳都按「背景 + 悬浮条」画。 */
    if (pg === 'strip') return floatShell(b);
    if (!focus) chrome += dev === 'desktop' ? '' : mnav() + mtab();
    if (pg === 'chat' || pg === 'overlays' || pg === 'share' || pg === 'search') {
      chrome += dev === 'desktop' ? composerDesk() : composerMob();
    }
    if (pg === 'files' && dev === 'desktop' && S.nw !== '1') chrome += previewFloat();
    var tool = dev === 'desktop' ? '<div class="ptool' + (focus ? ' focus' : '') + '"><h1>' + (TITLE[pg] === '聊天' && focus ? '' : (TITLE[pg] || '')) + '</h1><div class="tc-tools">' + (focus ? '' : tcapTools(pg)) + '</div><span class="grow"></span>' + (focus ? '' : '<div class="g2 tsearch" data-act="search">' + ic('search', 15) + '<span>搜索剪贴板</span>' + kbd('Ctrl F') + '</div>') + winbtns() + '</div>' : '';
    return '<div class="lens-scope" data-lens-scope><div class="stage" data-lens-stage><canvas class="aurora"></canvas></div>' +
      '<div class="g sheet' + (focus ? ' focus' : '') + '" data-lens="' + L('sheet') + '"><div class="sheet-in' + (focus ? ' focus' : '') + '">' +
      (focus || dev === 'mobile' ? '' : sidebar()) +
      '<div class="main">' + tool +
      '<div class="pane lens-scope" data-lens-scope><div class="stage inner" data-lens-stage><div class="pages">' + (b.stage || '') + '</div></div>' +
      '<div class="chrome">' + chrome + (b.float || '') + '</div></div></div></div></div></div>';
  }

  /* ---------- 选中态「液滴」定位 ---------- */
  /* animate=false：直接落位不走过渡。页面每次切换都是整帧重画，液滴若从坞顶「弹落」过来，
   * 在后台标签页里过渡被冻结，会一直停在顶部；落位不该依赖动画。 */
  function placeSel(root, animate) {
    root.querySelectorAll('.sel').forEach(function (sel) {
      if (!animate) sel.style.transition = 'none';
      var box = sel.parentElement;
      var on = box.querySelector(':scope > .on, :scope > * > .on, :scope button.on');
      if (!on) { sel.style.opacity = '0'; return; }
      sel.style.opacity = '';
      var br = box.getBoundingClientRect();
      var r = on.getBoundingClientRect();
      var k = br.width ? on.offsetWidth ? r.width / on.offsetWidth : 1 : 1;
      /* 液滴自带基础偏移（如 .dock .sel 的 left/top），位移要把它扣掉，否则整体偏右下。 */
      var bl = sel.offsetLeft, bt = sel.offsetTop;
      sel.style.width = (on.offsetWidth || r.width) + 'px';
      sel.style.height = (on.offsetHeight || r.height) + 'px';
      sel.style.transform = 'translate(' + ((r.left - br.left) / k - bl) + 'px,' + ((r.top - br.top) / k - bt) + 'px)';
      if (!animate) { void sel.offsetWidth; sel.style.transition = ''; }
    });
  }

  /* ---------- 状态与渲染 ---------- */
  function readHash() {
    var h = {}; location.hash.replace(/^#/, '').split('&').forEach(function (kv) {
      var p = kv.split('='); if (p[0]) h[p[0]] = decodeURIComponent(p[1] || '');
    });
    return h;
  }
  function writeHash() {
    var q = 'dev=' + S.dev + '&th=' + S.th + '&pg=' + S.pg + '&pal=' + S.pal + '&lens=' + (S.lens ? 1 : 0) + '&nw=' + (S.nw || '0');
    history.replaceState(null, '', '#' + q);
  }
  function render() {
    var pg = S.pg, dev = S.dev;
    if (dev === 'mobile' && pg === 'strip') pg = 'chat';
    if (dev === 'desktop' && pg === 'share') pg = 'chat';
    if (pg !== 'search') prevPg = pg;
    document.body.dataset.dev = dev;
    document.body.dataset.th = S.th;
    document.body.dataset.pg = pg;
    frame.dataset.pg = pg;
    frame.className = 'frame ' + dev + (dev === 'desktop' && S.nw === '1' ? ' narrow' : '');
    var b = BUILDERS[pg](dev);
    frame.innerHTML = CFG.shell === 'sheet' ? sheetShell(b) : floatShell(b);
    C.materialize(frame);
    placeSel(frame, false);
    /* 手机端大标题跟随内容滚动（iOS 做法）：插在滚动内容顶部。 */
    if (dev === 'mobile' && !FOCUS[pg] && pg !== 'settings') {
      var sc = frame.querySelector('.pages .scr');
      if (sc) sc.insertAdjacentHTML('afterbegin', '<h1 class="ltitle">' + (TITLE[pg] || '') + '</h1>');
    }
    frame.classList.toggle('scrolled', false);
    /* 聊天流与真实实现一致：新消息在底部，初始停在最新一条。 */
    var chat = frame.querySelector('.chat');
    if (chat) { chat.scrollTop = chat.scrollHeight; frame.classList.add('scrolled'); }
    var canvas = frame.querySelector('.aurora');
    C.drawAurora(canvas, canvas.parentElement.offsetWidth, canvas.parentElement.offsetHeight, C.palettes[S.pal][S.th === 'dark' ? 'dark' : 'light'], CFG.vivid, 7 + S.pal);
    C.scheduleRelens(frame, S.lens, 30);
    document.querySelectorAll('.pv-pages button').forEach(function (x) { x.classList.toggle('on', x.dataset.pg === pg); });
  }
  function go(pg) {
    if (S.dev === 'mobile' && pg === 'strip') return;
    if (S.dev === 'desktop' && pg === 'share') return;
    S.pg = pg; writeHash(); render();
  }

  var PG_LIST = [
    ['chat', '聊天'], ['files', '文件'], ['fav', '已收藏'], ['queue', '传输队列'], ['settings', '设置'],
    ['strip', '⌘K 浮条'], ['search', '搜索'], ['pairing', '配对向导'], ['onboarding', '首启引导'], ['revoked', '被撤销'],
    ['viewer', '图片查看'], ['overlays', '弹层/横幅'], ['share', '发送面板'], ['lab', '材质样张']
  ];
  function pvBar() {
    return '<header class="pv"><div class="pv-brand"><span class="pv-tag">版本 ' + CFG.v + '</span><b>' + CFG.name + '</b><span class="pv-sub">' + CFG.tag + '</span></div>' +
      '<nav class="pv-pages">' + PG_LIST.map(function (p) {
        var hide = (p[0] === 'strip' && S.dev === 'mobile') || (p[0] === 'share' && S.dev === 'desktop');
        return '<button data-pg="' + p[0] + '"' + (hide ? ' hidden' : '') + '>' + p[1] + '</button>';
      }).join('') + '</nav>' +
      '<div class="pv-opts"><div class="pvseg" data-k="dev"><button data-v="desktop">桌面</button><button data-v="mobile">手机</button></div>' +
      '<div class="pvseg" data-k="nw" id="pvnw"><button data-v="0">宽窗</button><button data-v="1">窄窗</button></div>' +
      '<div class="pvseg" data-k="th"><button data-v="light">浅色</button><button data-v="dark">深色</button></div>' +
      '<label class="pvsel">配色<select data-k="pal">' + C.palettes.map(function (p, i) { return '<option value="' + i + '">' + p.name + '</option>'; }).join('') + '</select></label>' +
      '<label class="pvchk"><input type="checkbox" data-k="lens"> 边缘折射</label>' +
      '<a class="pvlink" href="qcopy-glass-index.html">← 三版索引</a></div></header>';
  }

  function fit() {
    var fitEl = document.getElementById('fit'), wrap = document.getElementById('fitwrap');
    var w = S.dev === 'desktop' ? (S.nw === '1' ? 760 : 1280) : 390, h = S.dev === 'desktop' ? 800 : 844;
    var aw = wrap.clientWidth, ah = Math.max(320, window.innerHeight - document.querySelector('.pv').offsetHeight - 28);
    var s = Math.min(1, (aw - 8) / w, ah / h);
    fitEl.style.transform = 'scale(' + s + ')';
    fitEl.style.width = w + 'px';
    fitEl.style.height = h + 'px';
    wrap.style.height = (h * s + 12) + 'px';
    fitEl.style.marginLeft = Math.max(0, (aw - w * s) / 2) + 'px';
  }

  function syncBar() {
    document.querySelectorAll('.pvseg').forEach(function (seg) {
      var k = seg.dataset.k;
      seg.querySelectorAll('button').forEach(function (b) { b.classList.toggle('on', b.dataset.v === S[k]); });
    });
    var nwSeg = document.getElementById('pvnw');
    if (nwSeg) nwSeg.hidden = S.dev === 'mobile';
    document.querySelector('select[data-k=pal]').value = S.pal;
    document.querySelector('input[data-k=lens]').checked = S.lens;
  }

  window.QGlass = function (cfg) {
    CFG = cfg;
    var h = readHash();
    S = { dev: h.dev === 'mobile' ? 'mobile' : 'desktop', th: h.th === 'dark' ? 'dark' : 'light', pg: BUILDERS[h.pg] ? h.pg : 'chat', pal: C.palettes[+h.pal] ? +h.pal : 0, lens: h.lens !== '0', nw: h.nw === '1' ? '1' : '0' };
    document.body.classList.add('v' + cfg.v);
    document.getElementById('pvh').innerHTML = pvBar();
    frame = document.getElementById('frame');
    if (cfg.note) document.getElementById('pvnote').innerHTML = cfg.note;
    syncBar();
    render();
    fit();
    window.addEventListener('resize', function () { fit(); C.scheduleRelens(frame, S.lens, 120); });
    window.addEventListener('hashchange', function () {
      var h2 = readHash();
      if (h2.dev) S.dev = h2.dev === 'mobile' ? 'mobile' : 'desktop';
      if (h2.th) S.th = h2.th === 'dark' ? 'dark' : 'light';
      if (BUILDERS[h2.pg]) S.pg = h2.pg;
      if (C.palettes[+h2.pal]) S.pal = +h2.pal;
      S.lens = h2.lens !== '0';
      S.nw = h2.nw === '1' ? '1' : '0';
      syncBar(); render(); fit();
    });
    document.addEventListener('click', function (e) {
      var t;
      if ((t = e.target.closest('[data-nav]'))) { go(t.dataset.nav); return; }
      if ((t = e.target.closest('[data-pg]'))) { go(t.dataset.pg); syncBar(); return; }
      if ((t = e.target.closest('[data-act="search"]'))) { go(S.pg === 'search' ? prevPg : 'search'); return; }
      if ((t = e.target.closest('.pvseg button'))) { S[t.parentElement.dataset.k] = t.dataset.v; writeHash(); syncBar(); render(); fit(); return; }
      if ((t = e.target.closest('select[data-k=pal]'))) return;
      if ((t = e.target.closest('input[data-k=lens]'))) { S.lens = t.checked; writeHash(); C.relens(frame, S.lens); return; }
      if ((t = e.target.closest('.sw'))) { t.classList.toggle('on'); return; }
      if ((t = e.target.closest('.chips .chip, .seg3 span'))) {
        t.parentElement.querySelectorAll('.on').forEach(function (x) { x.classList.remove('on'); }); t.classList.add('on'); return;
      }
      if ((t = e.target.closest('[data-anc]'))) {
        document.querySelectorAll('[data-anc]').forEach(function (x) { x.classList.toggle('on', x.dataset.anc === t.dataset.anc); });
        var sec = document.querySelector('section[data-anc="' + t.dataset.anc + '"]');
        if (sec) sec.scrollIntoView({ behavior: 'smooth', block: 'start' });
        placeSel(frame); C.scheduleRelens(frame, S.lens, 350); return;
      }
      if ((t = e.target.closest('[data-step]'))) {
        var panes = frame.querySelectorAll('.gpane'), cur = +frame.querySelector('.gpane.on').dataset.pane + +t.dataset.step;
        cur = Math.max(0, Math.min(panes.length - 1, cur));
        panes.forEach(function (p) { p.classList.toggle('on', +p.dataset.pane === cur); });
        frame.querySelectorAll('.gstep').forEach(function (s, i) { s.classList.toggle('done', i < cur); s.classList.toggle('cur', i === cur); });
        frame.querySelector('[data-step="-1"]').disabled = cur === 0;
        frame.querySelector('[data-step="1"]').textContent = cur === panes.length - 1 ? '完成' : '下一步';
        return;
      }
      if ((t = e.target.closest('[data-slide]'))) {
        var n = +t.dataset.slide;
        frame.querySelectorAll('.slide').forEach(function (s) { s.classList.toggle('on', +s.dataset.slide === n); });
        frame.querySelectorAll('.pdots i').forEach(function (s, i) { s.classList.toggle('on', i === n); }); return;
      }
      if ((t = e.target.closest('.vseg button'))) { t.parentElement.querySelectorAll('button').forEach(function (x) { x.classList.remove('on'); }); t.classList.add('on'); }
    });
    document.addEventListener('change', function (e) {
      var t = e.target;
      if (t.matches('select[data-k=pal]')) { S.pal = +t.value; writeHash(); render(); }
    });
    /* 指针高光：玻璃上的镜面反光跟着指针走。 */
    document.addEventListener('pointermove', function (e) {
      var g = e.target.closest && e.target.closest('.g');
      if (!g) return;
      var r = g.getBoundingClientRect();
      g.style.setProperty('--mx', ((e.clientX - r.left) / r.width * 100).toFixed(1) + '%');
      g.style.setProperty('--my', ((e.clientY - r.top) / r.height * 100).toFixed(1) + '%');
    }, { passive: true });
    frame.addEventListener('scroll', function (e) {
      if (e.target.classList && e.target.classList.contains('scr')) frame.classList.toggle('scrolled', e.target.scrollTop > 44);
    }, true);
    document.addEventListener('transitionend', function (e) {
      if (e.target.classList && e.target.classList.contains('sel')) C.scheduleRelens(frame, S.lens, 10);
    });
  };
})();
