/* QCopy · 液态玻璃预览 · 共享内核
 * 1) 背景光晕（aurora）绘制：给玻璃提供可被折射的「背后内容」
 * 2) 折射引擎：把每个玻璃元素相对「舞台层」的位置做成位移贴图，
 *    用 SVG feDisplacementMap 让舞台层在玻璃边缘弯折；玻璃本体再用
 *    backdrop-filter 磨砂。对应 Flutter 侧 ImageFilter.shader（需 Impeller）。
 */
(function () {
  'use strict';
  var SVGNS = 'http://www.w3.org/2000/svg';
  var core = {};

  function rng(seed) {
    var a = seed >>> 0;
    return function () {
      a |= 0; a = (a + 0x6D2B79F5) | 0;
      var t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  function hexA(hex, a) {
    var n = parseInt(hex.slice(1), 16);
    return 'rgba(' + ((n >> 16) & 255) + ',' + ((n >> 8) & 255) + ',' + (n & 255) + ',' + a.toFixed(3) + ')';
  }

  /* 背景配色：每套含浅/深两版。刻意避开「紫蓝渐变」套路色。 */
  core.palettes = [
    { name: '晨光', light: { base: '#F2F4FA', blobs: ['#9FC2FF', '#FFC7A3', '#9FE3C0', '#C9BEFF'] },
      dark: { base: '#060912', blobs: ['#1E5BFF', '#0C8A9C', '#6A2BD0', '#B3265E'] } },
    { name: '苔原', light: { base: '#F2F5F1', blobs: ['#8FD9B4', '#B9E38E', '#8FD3D8', '#EDE39A'] },
      dark: { base: '#060A09', blobs: ['#0B8A66', '#3E8A1E', '#0A7E86', '#7A7A12'] } },
    { name: '暮色', light: { base: '#F8F4F1', blobs: ['#FFB89C', '#F9B4CC', '#BDB0FF', '#FFD98A'] },
      dark: { base: '#0C090F', blobs: ['#B32A52', '#6E2AA0', '#A85A1E', '#2438A8'] } },
    { name: '墨色', light: { base: '#F3F4F6', blobs: ['#C5CAD5', '#DBDFE7', '#BFC6D2', '#E2E5EB'] },
      dark: { base: '#07080B', blobs: ['#3A3F4B', '#2A2E38', '#404550', '#32363F'] } }
  ];

  /* 画背景：色晕锚在四周（中间留白给内容）+ 斜向光丝 + 颗粒 + 暗角。 */
  core.drawAurora = function (canvas, w, h, pal, vivid, seed) {
    var dpr = Math.min(window.devicePixelRatio || 1, 1.5);
    canvas.width = Math.max(1, Math.round(w * dpr));
    canvas.height = Math.max(1, Math.round(h * dpr));
    var x = canvas.getContext('2d');
    x.setTransform(dpr, 0, 0, dpr, 0, 0);
    x.fillStyle = pal.base;
    x.fillRect(0, 0, w, h);
    var dark = parseInt(pal.base.slice(1), 16) < 0x200000;
    var r = rng(seed);
    var R = Math.max(w, h), M = Math.min(w, h);
    var anchors = [[0, -.04], [1.04, .02], [.98, 1.04], [.02, 1.04], [.5, -.12], [1.12, .5], [-.12, .5], [.5, 1.12], [.78, .1], [.22, .92]];
    anchors.forEach(function (a, i) {
      var cx = (a[0] + (r() - 0.5) * 0.08) * w;
      var cy = (a[1] + (r() - 0.5) * 0.08) * h;
      var rad = M * (dark ? 0.24 : 0.22) + r() * R * 0.17;
      var col = pal.blobs[i % pal.blobs.length];
      var alpha = Math.min(1, (dark ? 0.92 : 0.96) * vivid * (0.62 + r() * 0.38));
      var g = x.createRadialGradient(cx, cy, 0, cx, cy, rad);
      g.addColorStop(0, hexA(col, alpha));
      g.addColorStop(0.5, hexA(col, alpha * 0.62));
      g.addColorStop(1, hexA(col, 0));
      x.fillStyle = g;
      x.fillRect(cx - rad, cy - rad, rad * 2, rad * 2);
    });
    /* 斜向液态色带：有可辨软边的椭圆色带，是让边缘折射「看得见」的中频结构。 */
    for (var s = 0; s < 5; s++) {
      var cx = (0.12 + r() * 0.76) * w, cy = (0.12 + r() * 0.76) * h;
      var len = (0.26 + r() * 0.22) * R, th = (0.03 + r() * 0.028) * R;
      var ang = -0.6 + (r() - 0.5) * 0.5;
      var sc = pal.blobs[(s + 2) % pal.blobs.length];
      var sa = (dark ? 0.5 : 0.34) * vivid;
      x.save();
      x.translate(cx, cy);
      x.rotate(ang);
      x.scale(len, th);
      var sg = x.createRadialGradient(0, 0, 0, 0, 0, 1);
      sg.addColorStop(0, hexA(sc, sa));
      sg.addColorStop(0.7, hexA(sc, sa * 0.92));
      sg.addColorStop(1, hexA(sc, 0));
      x.fillStyle = sg;
      x.beginPath();
      x.arc(0, 0, 1, 0, Math.PI * 2);
      x.fill();
      x.restore();
    }
    /* 顶部柔光。 */
    var top = x.createLinearGradient(0, 0, 0, h * 0.5);
    top.addColorStop(0, dark ? 'rgba(255,255,255,.05)' : 'rgba(255,255,255,.5)');
    top.addColorStop(1, 'rgba(255,255,255,0)');
    x.fillStyle = top;
    x.fillRect(0, 0, w, h * 0.5);
    if (dark) {
      var vg = x.createRadialGradient(w / 2, h / 2, Math.min(w, h) * 0.3, w / 2, h / 2, R * 0.75);
      vg.addColorStop(0, 'rgba(0,0,0,0)');
      vg.addColorStop(1, 'rgba(0,0,0,.42)');
      x.fillStyle = vg;
      x.fillRect(0, 0, w, h);
    }
    /* 颗粒。 */
    var img = x.getImageData(0, 0, canvas.width, canvas.height), d = img.data;
    var amp = dark ? 5 : 3.5;
    for (var k = 0; k < d.length; k += 4) {
      var n = (r() - 0.5) * amp * 2;
      d[k] += n; d[k + 1] += n; d[k + 2] += n;
    }
    x.putImageData(img, 0, 0);
  };

  /* 位移贴图：R/G 通道编码位移方向，(128,128) 为不动。
   * mode=rim：只在边缘带内向内取样（放大式弯折）；mode=lens：整体凸透镜。 */
  var mapCache = new Map();
  core.makeMap = function (w, h, r, o) {
    w = Math.max(2, Math.round(w)); h = Math.max(2, Math.round(h));
    r = Math.max(0, Math.min(r, Math.min(w, h) / 2));
    var key = [w, h, r, o.band, o.pow, o.mode || 'rim'].join('x');
    if (mapCache.has(key)) return mapCache.get(key);
    var c = document.createElement('canvas');
    c.width = w; c.height = h;
    var x = c.getContext('2d');
    var img = x.createImageData(w, h), d = img.data;
    var hw = w / 2, hh = h / 2, cx = hw - r, cy = hh - r;
    var band = Math.max(1, o.band), pw = o.pow || 1.6, lens = o.mode === 'lens';
    var R2 = Math.min(w, h) / 2;
    for (var j = 0; j < h; j++) {
      var ay = j + 0.5 - hh, say = ay < 0 ? -1 : 1, qy = Math.abs(ay) - cy;
      for (var i = 0; i < w; i++) {
        var ax = i + 0.5 - hw, sax = ax < 0 ? -1 : 1, qx = Math.abs(ax) - cx;
        var ox = Math.max(qx, 0), oy = Math.max(qy, 0);
        var sdf = Math.min(Math.max(qx, qy), 0) + Math.sqrt(ox * ox + oy * oy) - r;
        var fx = 0, fy = 0;
        if (sdf < 0.5) {
          var inside = Math.min(1, Math.max(0, 0.5 - sdf));
          var nx, ny;
          if (qx > 0 && qy > 0) {
            var l = Math.sqrt(qx * qx + qy * qy) || 1;
            nx = sax * qx / l; ny = say * qy / l;
          } else if (qx > qy) { nx = sax; ny = 0; } else { nx = 0; ny = say; }
          var amp;
          if (lens) {
            var dist = Math.sqrt(ax * ax + ay * ay) / R2;
            amp = Math.pow(Math.min(1, dist), pw) * Math.min(1, Math.max(0, 1 + sdf / Math.min(band, 6)));
          } else {
            amp = Math.pow(Math.min(1, Math.max(0, 1 + sdf / band)), pw);
          }
          fx = -nx * amp * inside; fy = -ny * amp * inside;
        }
        var k = (j * w + i) * 4;
        d[k] = 128 + Math.round(127 * fx);
        d[k + 1] = 128 + Math.round(127 * fy);
        d[k + 2] = 128; d[k + 3] = 255;
      }
    }
    x.putImageData(img, 0, 0);
    var url = c.toDataURL('image/png');
    if (mapCache.size > 80) mapCache.clear();
    mapCache.set(key, url);
    return url;
  };

  function svg(tag, attrs) {
    var n = document.createElementNS(SVGNS, tag);
    for (var k in attrs) n.setAttribute(k, attrs[k]);
    return n;
  }

  /* 中心深磨砂层：给每块玻璃外挂一个「同层兄弟」.qg-deep，位置按玻璃件的布局几何同步。
   * 不能做成玻璃件的子层 —— 实测手机端上玻璃件内部子层的背景滤镜完全不生效，
   * 而玻璃件自身的滤镜两端都生效；自身带了滤镜，子层又磨不到页面内容。
   * 所以：底磨砂放玻璃件自身（见样式 .g），深磨砂外挂成紧挨在它前面的兄弟层。 */
  function placeDeep(root, on) {
    root.querySelectorAll('[data-lens]').forEach(function (el) {
      var prev = el.previousElementSibling;
      var d = prev && prev.classList.contains('qg-deep') ? prev : null;
      var hide = function () { if (d) d.style.display = 'none'; };
      if (!on || el.offsetParent === null) return hide();
      var cs = getComputedStyle(el);
      if (cs.visibility === 'hidden' || parseFloat(cs.opacity) < 0.02) return hide();
      var rb = parseFloat(cs.getPropertyValue('--rb')) || 0;
      var w = el.offsetWidth - 2 * rb, h = el.offsetHeight - 2 * rb;
      if (w < 8 || h < 8) return hide();
      if (!d) {
        d = el.ownerDocument.createElement('div');
        d.className = 'qg-deep';
        el.parentNode.insertBefore(d, el);
      }
      var m = /matrix\(([^)]+)\)/.exec(cs.transform);
      var tx = 0, ty = 0;
      if (m) { tx = parseFloat(m[1].split(',')[4]) || 0; ty = parseFloat(m[1].split(',')[5]) || 0; }
      var radius = Math.max(parseFloat(cs.borderTopLeftRadius) || 0, parseFloat(cs.borderTopRightRadius) || 0,
        parseFloat(cs.borderBottomLeftRadius) || 0, parseFloat(cs.borderBottomRightRadius) || 0);
      var css = 'display:block;left:' + (el.offsetLeft + tx + rb) + 'px;top:' + (el.offsetTop + ty + rb) +
        'px;width:' + w + 'px;height:' + h + 'px;border-radius:' + Math.max(0, radius - rb) +
        'px;z-index:' + (cs.zIndex === 'auto' ? 0 : cs.zIndex) + ';--m-deep:' + cs.getPropertyValue('--m-deep');
      var fe = cs.getPropertyValue('--fe');
      if (fe) css += ';--fe:' + fe;
      d.style.cssText = css;
    });
  }

  /* 给每个「舞台层」生成一条 SVG 滤镜：舞台层里被玻璃盖住的地方按贴图弯折。 */
  var seq = 0;
  core.relens = function (root, on) {
    var defs = root.ownerDocument.getElementById('qg-defs');
    if (!defs) {
      var holder = svg('svg', { id: 'qg-holder', 'aria-hidden': 'true',
        style: 'position:absolute;width:0;height:0;overflow:hidden;pointer-events:none' });
      defs = svg('defs', { id: 'qg-defs' });
      holder.appendChild(defs);
      document.body.appendChild(holder);
    }
    while (defs.firstChild) defs.removeChild(defs.firstChild);
    var stages = root.querySelectorAll('[data-lens-stage]');
    stages.forEach(function (st) { st.style.filter = ''; });
    placeDeep(root, on);
    if (!on) return;
    stages.forEach(function (stage) {
      var scope = stage.parentElement;
      if (!scope || !scope.hasAttribute('data-lens-scope')) return;
      var k = stage.offsetWidth ? stage.getBoundingClientRect().width / stage.offsetWidth : 1;
      if (!k) return;
      var sr = stage.getBoundingClientRect();
      var items = [];
      scope.querySelectorAll('[data-lens]').forEach(function (el) {
        if (el.closest('[data-lens-stage]')) return;
        if (el.offsetParent === null) return;
        var cs = getComputedStyle(el);
        if (cs.visibility === 'hidden' || parseFloat(cs.opacity) < 0.02) return;
        var r = el.getBoundingClientRect();
        var w = r.width / k, h = r.height / k;
        if (w < 4 || h < 4) return;
        var dx = (r.left - sr.left) / k, dy = (r.top - sr.top) / k;
        if (dx + w <= 0 || dy + h <= 0 || dx >= sr.width / k || dy >= sr.height / k) return;
        var o = {};
        try { o = JSON.parse(el.getAttribute('data-lens') || '{}'); } catch (e) { /* ignore */ }
        var corners = ['borderTopLeftRadius', 'borderTopRightRadius', 'borderBottomRightRadius', 'borderBottomLeftRadius'].map(function (p) {
          return ((parseFloat(cs[p]) || 0) / k).toFixed(2) + 'px';
        });
        var radius = Math.max.apply(null, corners.map(parseFloat));
        /* 折射强度随尺寸加权：小件保持基准位移（整件被拧成一团会糊），大件才吃满版本倍率。 */
        var lim = Math.min(w, h), mul = o.m || 1, base = (o.D || 16) / mul;
        var wt = Math.max(0, Math.min(1, (lim - 44) / 200));
        items.push({ dx: dx, dy: dy, w: w, h: h, D: Math.min(base * (1 + (mul - 1) * wt), lim * 0.8),
          map: core.makeMap(w, h, radius, o) });
      });
      if (!items.length) return;
      var id = 'qg-lens-' + (++seq);
      var f = svg('filter', { id: id, x: '0', y: '0', width: '100%', height: '100%',
        filterUnits: 'objectBoundingBox', primitiveUnits: 'userSpaceOnUse',
        'color-interpolation-filters': 'sRGB' });
      /* 所有元素的边缘折射从 SourceGraphic 起依次串联成一条链。
       * 真色散（三路通道分离再相加）在这里实测不可靠：页面里同时有画布层和
       * 滚动层时，输出会把半透明叠加层画在黑色上，已放弃；色散改由 CSS 光谱内缘模拟。 */
      var prev = 'SourceGraphic';
      items.forEach(function (it, i) {
        f.appendChild(svg('feFlood', { 'flood-color': 'rgb(128,128,128)', result: 'n' + i }));
        f.appendChild(svg('feImage', { x: it.dx.toFixed(2), y: it.dy.toFixed(2),
          width: it.w.toFixed(2), height: it.h.toFixed(2), preserveAspectRatio: 'none',
          href: it.map, result: 'm' + i }));
        f.appendChild(svg('feComposite', { in: 'm' + i, in2: 'n' + i, operator: 'over', result: 'mm' + i }));
        f.appendChild(svg('feDisplacementMap', { in: prev, in2: 'mm' + i, scale: (2 * it.D).toFixed(2),
          xChannelSelector: 'R', yChannelSelector: 'G', result: 'd' + i }));
        prev = 'd' + i;
      });
      defs.appendChild(f);
      stage.style.filter = 'url(#' + id + ')';
    });
  };

  var timer = 0;
  core.scheduleRelens = function (root, on, delay) {
    clearTimeout(timer);
    timer = setTimeout(function () { core.relens(root, on); }, delay == null ? 50 : delay);
  };

  /* 给 .g 元素补上材质层：fill（磨砂）/ shine（随指针高光）/ rim（边缘高光）。 */
  core.materialize = function (root) {
    root.querySelectorAll('.g').forEach(function (g) {
      if (g.dataset.mat) return;
      g.dataset.mat = '1';
      ['shine', 'rim'].forEach(function (n) {
        var d = document.createElement('div');
        d.className = 'gl ' + n;
        g.insertBefore(d, g.firstChild);
      });
    });
  };

  window.QGlassCore = core;
})();
