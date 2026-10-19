(() => {
  "use strict";

  document.documentElement.classList.add("js");

  const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

  /* ---------- 场景与视图 ---------- */

  const chips = $$(".chip");
  const views = $$(".mock-view");
  const screens = $$(".screen");
  const win = $("#appWindow");
  const winTitle = $("#windowTitle");

  const TITLES = { hub: "QCopy 管理后台", client: "QCopy" };
  const CHIP_OF = {
    "hub-dashboard": "hub", "hub-history": "hub", "hub-devices": "hub",
    "hub-pairing": "hub", "hub-calendar": "hub", "hub-settings": "hub",
    assistant: "assistant", files: "files", pairing: "pairing", settings: "assistant",
  };

  const sceneOf = (v) => (v.startsWith("hub-") ? "hub" : "client");

  let activeView = "hub-dashboard";
  let interacted = false;

  function show(view) {
    activeView = view;
    const scene = sceneOf(view);

    win.dataset.scene = scene;
    win.dataset.view = view;
    winTitle.textContent = TITLES[scene];

    for (const s of screens) s.hidden = s.dataset.scene !== scene;
    for (const n of $$(".mock-nav-item")) n.classList.toggle("is-active", n.dataset.view === view);
    for (const v of views) {
      const on = v.dataset.view === view;
      v.classList.toggle("is-active", on);
      v.hidden = !on;
    }
    for (const c of chips) {
      const on = c.dataset.chip === CHIP_OF[view];
      c.classList.toggle("is-active", on);
      c.setAttribute("aria-selected", on);
    }
  }

  const CHIP_TARGET = { hub: "hub-dashboard", assistant: "assistant", files: "files", pairing: "pairing" };

  for (const c of chips) {
    c.addEventListener("click", () => {
      interacted = true;
      show(CHIP_TARGET[c.dataset.chip]);
    });
  }

  // 页面内跳转:终端 AppBar 图标 / 设置里的「开始配对」/ 中枢侧栏
  for (const el of $$("[data-view]")) {
    if (el.classList.contains("mock-view") || el.classList.contains("screen")) continue;
    el.addEventListener("click", () => {
      interacted = true;
      show(el.dataset.view);
    });
  }

  /* ---------- 自动演示 ---------- */

  const cycle = ["hub-dashboard", "assistant", "files", "pairing", "hub-devices"];

  if (!reduceMotion) {
    let i = 0;
    setInterval(() => {
      if (interacted || document.hidden) return;
      i = (i + 1) % cycle.length;
      show(cycle[i]);
    }, 7000);
    const stop = () => { interacted = true; };
    window.addEventListener("pointerdown", stop, { once: true, capture: true });
    window.addEventListener("keydown", stop, { once: true, capture: true });
  }

  /* ---------- Toast ---------- */

  const toast = $("#mockToast");
  let toastTimer;

  function showToast(msg) {
    toast.textContent = msg;
    toast.classList.add("is-visible");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.classList.remove("is-visible"), 2200);
  }

  const clock = () => {
    const d = new Date();
    return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
  };

  /* ---------- 助手页:气泡流 ---------- */

  const chat = $("#chat");
  const peerLines = [
    "会议改到明天上午 10 点，会议室 B12",
    "强调色用 RGB(79, 70, 229)",
    "https://qcopy.local/guide/pairing",
    "收件人：list@qcopy.local",
  ];
  let peerIdx = 0;

  function addBubble(text, side) {
    const b = document.createElement("div");
    b.className = `bubble ${side}`;
    b.innerHTML = '<div class="bubble-body"></div><span class="bubble-ts"></span>';
    $(".bubble-body", b).textContent = text;
    $(".bubble-ts", b).textContent = clock();
    chat.appendChild(b);
    const bubbles = $$(".bubble", chat);
    if (bubbles.length > 6) bubbles[0].remove();
    chat.scrollTop = chat.scrollHeight;
  }

  const input = $("#composerInput");

  function send() {
    const text = input.value.trim() || "刚从手机端复制过来的内容";
    addBubble(text, "own");
    input.value = "";
    showToast("已发送到 小米 14");
  }

  $("#composerSend").addEventListener("click", () => { interacted = true; send(); });
  input.addEventListener("keydown", (e) => {
    if (e.key === "Enter") { interacted = true; send(); }
  });

  /* ---------- history 弹窗 ---------- */

  const pop = $("#historyPop");

  $("#openHistory").addEventListener("click", () => {
    interacted = true;
    pop.hidden = false;
  });

  $("#closeHistory").addEventListener("click", () => { pop.hidden = true; });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && !pop.hidden) pop.hidden = true;
  });

  /* ---------- 文件窗口:下载进度 ---------- */

  const transferBar = $("#transferBar");
  const transferPct = $("#transferPct");
  const transferFiles = ["产品发布会-剪辑版.mp4", "设计素材-图标集.zip", "周报-第42周.docx"];
  let fileIdx = 0;
  let pct = reduceMotion ? 47 : 0;

  function renderProgress() {
    transferBar.style.width = pct + "%";
    transferPct.textContent = pct + "%";
  }

  if (!reduceMotion) {
    setInterval(() => {
      if (document.hidden || activeView !== "files") return;
      pct += 6 + Math.floor(Math.random() * 9);
      if (pct >= 100) {
        pct = 100;
        renderProgress();
        setTimeout(() => {
          if (document.hidden) return;
          fileIdx = (fileIdx + 1) % transferFiles.length;
          $("#transferRowName").textContent = transferFiles[fileIdx];
          pct = 0;
          renderProgress();
        }, 1400);
      } else {
        renderProgress();
      }
    }, 900);
  }
  renderProgress();

  /* ---------- 配对引导:发现 / 地址 / 指纹 / 握手 ---------- */

  const panes = $$(".gpane");
  const gsegs = $$(".gseg");
  const gPrev = $("#guidePrev");
  const gNext = $("#guideNext");
  const gAbort = $("#guideAbort");
  // 文案取自 l10n/app_zh.arb,产品里就是半角逗号,照抄不改
  const PREV_LABEL = { 1: "重新搜索", 2: "上一步", 3: "上一步", 4: "返回重填" };
  const NEXT_LABEL = { 1: "手动输入地址", 2: "下一步", 3: "确认一致, 继续", 4: "完成, 开始使用" };
  let step = 1;

  function renderGuide() {
    for (const p of panes) p.hidden = Number(p.dataset.pane) !== step;
    for (const s of gsegs) {
      s.classList.toggle("is-active", Number(s.dataset.step) === step);
      s.classList.toggle("is-done", Number(s.dataset.step) < step);
    }
    gPrev.textContent = PREV_LABEL[step];
    gPrev.hidden = step === 4;
    gAbort.hidden = step !== 3;
    gNext.textContent = NEXT_LABEL[step];
  }

  gNext.addEventListener("click", () => {
    interacted = true;
    if (step < 4) { step += 1; renderGuide(); return; }
    step = 1;
    renderGuide();
    show("assistant");
    showToast("配对完成，已回到助手页");
  });

  gPrev.addEventListener("click", () => {
    interacted = true;
    if (step === 1) { showToast("已重新搜索局域网中枢"); return; }
    step -= 1;
    renderGuide();
  });

  gAbort.addEventListener("click", () => {
    interacted = true;
    step = 1;
    renderGuide();
    showToast("指纹不符，已中止配对");
  });

  for (const s of gsegs) {
    s.addEventListener("click", () => {
      interacted = true;
      step = Number(s.dataset.step);
      renderGuide();
    });
  }

  $(".hub-card-row").addEventListener("click", () => {
    interacted = true;
    step = 2;
    renderGuide();
  });

  renderGuide();

  /* ---------- 中枢:KPI 跳动 / 刷新 / 吊销 / 保留天数 ---------- */

  const kpiToday = $("#kpiToday");
  let today = Number(kpiToday.textContent);

  function bumpKpi() {
    today += 1;
    kpiToday.textContent = today;
    if (reduceMotion) return;
    kpiToday.classList.remove("bump");
    void kpiToday.offsetWidth;
    kpiToday.classList.add("bump");
  }

  $(".hub-refresh").addEventListener("click", () => {
    interacted = true;
    showToast("数据已刷新");
  });

  $("#deviceRows").addEventListener("click", (e) => {
    const btn = e.target.closest(".hub-btn-danger");
    if (!btn) return;
    interacted = true;
    const row = btn.closest("tr");
    row.classList.add("is-leaving");
    setTimeout(() => row.remove(), 300);
    showToast(`已吊销 ${btn.dataset.device}（演示数据）`);
  });

  for (const seg of $$(".hub-seg")) {
    seg.addEventListener("click", () => {
      interacted = true;
      for (const s of seg.parentElement.children) s.classList.toggle("is-active", s === seg);
      showToast(`历史保留改为 ${seg.textContent}`);
    });
  }

  /* ---------- 终端设置:主题 / 语言分段 ---------- */

  for (const seg of $$(".seg-i")) {
    seg.addEventListener("click", () => {
      interacted = true;
      for (const s of seg.parentElement.children) s.classList.toggle("is-active", s === seg);
    });
  }

  /* ---------- 开关(中枢 + 终端共用) ---------- */

  for (const t of $$(".toggle")) {
    t.addEventListener("click", () => {
      const on = t.classList.toggle("is-on");
      t.setAttribute("aria-checked", on);
      interacted = true;
      showToast(on ? "已开启" : "已关闭");
    });
  }

  /* ---------- 中枢:日历热力 ---------- */

  (function buildCalendar() {
    const cal = $("#hubCal");
    let seed = 20261019;
    const rand = () => {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    };
    // 2026-10-01 是周四,周一为一周起点 → 前 3 格属上月
    for (let i = 0; i < 35; i++) {
      const cell = document.createElement("i");
      const day = i - 2;
      if (i < 3 || day > 31) cell.className = "muted";
      else if (day > 19) cell.className = "future";
      else {
        const r = rand();
        cell.className = r > 0.72 ? "lv3" : r > 0.45 ? "lv2" : r > 0.22 ? "lv1" : "";
      }
      cal.appendChild(cell);
    }
  })();

  /* ---------- 滚动进场 ---------- */

  if (reduceMotion || !("IntersectionObserver" in window)) {
    $$(".reveal").forEach((el) => el.classList.add("in"));
  } else {
    const io = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (!e.isIntersecting) continue;
          e.target.classList.add("in");
          io.unobserve(e.target);
        }
      },
      { threshold: 0.12 }
    );
    $$(".reveal").forEach((el) => io.observe(el));
  }

  /* ---------- 全局心跳:对端气泡 + KPI ---------- */

  let tick = 0;

  setInterval(() => {
    if (document.hidden) return;
    tick += 1;
    if (activeView === "assistant" && tick % 7 === 3) {
      addBubble(peerLines[peerIdx++ % peerLines.length], "peer");
    }
    if (activeView === "hub-dashboard" && tick % 8 === 0) bumpKpi();
  }, 1000);

  show("hub-dashboard");
})();
