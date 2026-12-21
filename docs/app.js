(function () {
  "use strict";

  const SHA = {
    fusion: "490a6ac28fac525150f35dd9abcc7285e8b963a9867a8751c2bb6cf09868b9ac",
    standalone: "f2b7003c0ce3e02a960b509395a1671d89cc52106be3d4412f9cb0e5ae67f4fc"
  };

  /* ---------- Copy SHA-256 ---------- */
  document.querySelectorAll("[data-copy-sha]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const key = btn.dataset.copySha;
      navigator.clipboard?.writeText(SHA[key] || "").catch(() => {});
      const orig = btn.textContent;
      btn.textContent = "已复制";
      setTimeout(() => (btn.textContent = orig), 1500);
    });
  });

  /* ---------- Interactive Dual-System Viewfinder Simulator ---------- */
  const LEICA_PRESETS = [
    { id: "auth", name: "徕卡经典", filter: "contrast(1.15) saturate(0.90) brightness(0.96)" },
    { id: "vib", name: "徕卡生动", filter: "contrast(1.10) saturate(1.24) brightness(1.02)" },
    { id: "m9", name: "徕卡 M9", filter: "contrast(1.20) saturate(1.10) brightness(0.95) sepia(0.08)" },
    { id: "bwn", name: "自然黑白", filter: "grayscale(1) contrast(1.08)" },
    { id: "bwhc", name: "黑白高对比", filter: "grayscale(1) contrast(1.36) brightness(0.95)" },
    { id: "bleach", name: "徕卡漂白", filter: "contrast(1.26) saturate(0.52) brightness(0.96)" },
    { id: "blue", name: "徕卡蓝调", filter: "contrast(1.12) saturate(0.96) hue-rotate(-14deg)" },
    { id: "sepia", name: "徕卡褐调", filter: "sepia(0.58) contrast(1.12)" },
    { id: "cream", name: "奶油", filter: "contrast(0.94) saturate(0.92) brightness(1.08) sepia(0.08)" },
    { id: "fresh", name: "清新", filter: "contrast(1.03) saturate(1.10) brightness(1.05) hue-rotate(-6deg)" },
    { id: "orig", name: "原图", filter: "none" }
  ];

  const HASSLE_PRESETS = [
    { id: "cine", name: "哈苏电影", filter: "contrast(1.16) saturate(0.94) brightness(0.94) sepia(0.08)" },
    { id: "xpan", name: "XPAN 正片", filter: "contrast(1.16) saturate(0.84)" },
    { id: "portra", name: "Portra 400", filter: "contrast(0.96) saturate(1.10) sepia(0.14) brightness(1.03)" },
    { id: "ektar", name: "Ektar 100", filter: "contrast(1.18) saturate(1.30)" },
    { id: "velvia", name: "Velvia 50", filter: "contrast(1.24) saturate(1.40)" },
    { id: "trix", name: "Tri-X 400", filter: "grayscale(1) contrast(1.35)" },
    { id: "800t", name: "CineStill 800T", filter: "contrast(1.15) saturate(1.16) hue-rotate(-14deg)" },
    { id: "zeiss", name: "vivo 蔡司", filter: "contrast(1.06) saturate(0.98) brightness(1.02)" }
  ];

  const simShell = document.getElementById("sim-shell");
  const simVf = document.getElementById("sim-vf");
  const simImg = document.getElementById("sim-img");
  const simPresetsBox = document.getElementById("sim-presets");
  const simStatus = document.getElementById("sim-status");
  const focalToast = document.getElementById("focal-toast");
  const shutterBtn = document.getElementById("btn-shutter-sim");

  const leicaCtrl = document.getElementById("leica-controls");
  const hassleCtrl = document.getElementById("hassel-controls");
  const fovBar = document.getElementById("fov-bar");
  const btnLook = document.getElementById("btn-look");
  const btnRes = document.getElementById("btn-res");
  const btnRear = document.getElementById("btn-rear");
  const btnHalo = document.getElementById("btn-halo");
  const btnRearMenu = document.getElementById("btn-rear-menu");
  const rearMenuBox = document.getElementById("rear-menu-box");
  const rearMenuMain = document.getElementById("rear-menu-main");
  const rearMenuAspect = document.getElementById("rear-menu-aspect");
  const btnRearBack = document.getElementById("btn-rear-back");
  const simStar = document.getElementById("sim-starburst");
  const simFrBox = document.getElementById("sim-fr-box");
  const simFrTip = document.getElementById("sim-fr-tip");

  let brand = "leica";
  let activePreset = LEICA_PRESETS[0];
  let isVibrant = false;
  let is50M = false;
  let isRear = false;
  let isHalo = false;
  let hdrOn = true;
  let frOn = false;
  let starLevel = 0;
  let focal1xStep = 0;
  const focal1xValues = [23, 28, 35];
  let focal2xVal = 46;
  let focal10xVal = 10;
  let toastTimer = null;

  function showFocalToast(txt) {
    if (!focalToast) return;
    focalToast.textContent = txt;
    focalToast.classList.add("visible");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => focalToast.classList.remove("visible"), 1300);
  }

  function renderPresetButtons() {
    if (!simPresetsBox) return;
    simPresetsBox.innerHTML = "";
    const list = brand === "leica" ? LEICA_PRESETS : HASSLE_PRESETS;
    list.forEach((p, idx) => {
      const b = document.createElement("button");
      b.className = "chip" + (brand === "hassel" ? " orange" : "") + (p.id === activePreset.id || (idx === 0 && !list.includes(activePreset)) ? " active" : "");
      b.textContent = p.name;
      b.addEventListener("click", () => {
        activePreset = p;
        renderPresetButtons();
        updateSim();
      });
      simPresetsBox.appendChild(b);
    });
  }

  function updateSim() {
    const smooth = Number(document.getElementById("b-smooth")?.value || 0);
    const bright = Number(document.getElementById("b-bright")?.value || 0);
    const warm = Number(document.getElementById("b-warm")?.value || 0);

    let f = activePreset.filter === "none" ? "" : activePreset.filter + " ";
    if (brand === "hassel" && hdrOn) f += "contrast(1.04) brightness(1.04) ";
    if (bright > 0) f += `brightness(${(1 + bright * 0.0022).toFixed(2)}) `;
    if (warm > 0) f += `sepia(${(warm * 0.0025).toFixed(2)}) `;
    if (smooth > 0) f += `blur(${(smooth * 0.008).toFixed(2)}px) `;
    if (simImg) simImg.style.filter = f.trim() || "none";

    if (simStatus) {
      if (brand === "leica") {
        simStatus.textContent = `当前：${activePreset.name} · ${is50M ? "50M" : "12.5M"} · ${isRear ? "ESP 背屏 16:10" : "主屏"} · 美颜 ${smooth + bright + warm > 0 ? "开" : "关"}`;
      } else {
        simStatus.textContent = `当前：${activePreset.name} · AI HDR ${hdrOn ? "开" : "关"} · 星芒 ${["关", "f/1.48", "f/2.0", "f/2.8", "f/4.0"][starLevel]}`;
      }
    }
  }

  document.querySelectorAll("[data-brand]").forEach((btn) => {
    btn.addEventListener("click", () => {
      brand = btn.dataset.brand;
      document.querySelectorAll("[data-brand]").forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");

      const isL = brand === "leica";
      leicaCtrl.style.display = isL ? "flex" : "none";
      fovBar.style.display = isL ? "flex" : "none";
      hasselCtrl.style.display = isL ? "none" : "flex";
      shutterBtn.classList.toggle("hassle", !isL);
      simShell.classList.toggle("moss", !isL);
      rearMenuBox.classList.remove("open");

      if (isL) {
        activePreset = isVibrant ? LEICA_PRESETS[1] : LEICA_PRESETS[0];
        simVf.className = "sim-vf" + (isRear ? " ratio-16-10" : "");
        simImg.src = "assets/samples/x2d-4-3.jpg";
        simStar.classList.remove("visible");
        simFrBox.classList.remove("visible");
        simFrTip.classList.remove("visible");
      } else {
        activePreset = HASSLE_PRESETS[0];
        simVf.className = "sim-vf ratio-xpan";
        simImg.src = "assets/samples/xpan-65-24.jpg";
      }
      renderPresetButtons();
      updateSim();
    });
  });

  btnLook?.addEventListener("click", () => {
    isVibrant = !isVibrant;
    btnLook.textContent = isVibrant ? "生动" : "经典";
    activePreset = isVibrant ? LEICA_PRESETS[1] : LEICA_PRESETS[0];
    renderPresetButtons();
    updateSim();
  });

  btnRes?.addEventListener("click", () => {
    is50M = !is50M;
    btnRes.textContent = is50M ? "50M" : "12.5M";
    btnRes.classList.toggle("active", is50M);
    document.getElementById("rear-res-val").textContent = is50M ? "50M" : "12.5M";
    updateSim();
  });

  btnRear?.addEventListener("click", () => {
    isRear = !isRear;
    btnRear.classList.toggle("active", isRear);
    btnHalo.style.display = isRear ? "inline-flex" : "none";
    btnRearMenu.style.display = isRear ? "inline-flex" : "none";
    simVf.classList.toggle("ratio-16-10", isRear);
    if (!isRear) {
      isHalo = false;
      simVf.classList.remove("fill-halo");
      rearMenuBox.classList.remove("open");
    }
    updateSim();
  });

  btnHalo?.addEventListener("click", () => {
    isHalo = !isHalo;
    btnHalo.textContent = isHalo ? "补光灯常亮" : "补光灯关";
    btnHalo.classList.toggle("active", isHalo);
    document.getElementById("rear-halo-val").textContent = isHalo ? "常亮" : "关";
    simVf.classList.toggle("fill-halo", isHalo);
  });

  btnRearMenu?.addEventListener("click", () => {
    const open = rearMenuBox.classList.toggle("open");
    btnRearMenu.classList.toggle("active", open);
    rearMenuMain.style.display = "grid";
    rearMenuAspect.style.display = "none";
    btnRearBack.style.display = "none";
  });

  document.getElementById("btn-open-aspect")?.addEventListener("click", () => {
    rearMenuMain.style.display = "none";
    rearMenuAspect.style.display = "grid";
    btnRearBack.style.display = "inline-flex";
  });

  btnRearBack?.addEventListener("click", () => {
    rearMenuMain.style.display = "grid";
    rearMenuAspect.style.display = "none";
    btnRearBack.style.display = "none";
  });

  document.querySelectorAll("[data-pick-aspect]").forEach((b) => {
    b.addEventListener("click", () => {
      const r = b.dataset.pickAspect;
      document.getElementById("rear-aspect-val").textContent = r;
      simVf.classList.remove("ratio-3-2", "ratio-16-10");
      if (r === "3:2") simVf.classList.add("ratio-3-2");
      if (r === "16:10") simVf.classList.add("ratio-16-10");
      // Native rule: return to parent dropdown menu while keeping menu open
      rearMenuMain.style.display = "grid";
      rearMenuAspect.style.display = "none";
      btnRearBack.style.display = "none";
    });
  });

  document.getElementById("btn-rear-res-tile")?.addEventListener("click", () => btnRes?.click());
  document.getElementById("btn-rear-halo-tile")?.addEventListener("click", () => btnHalo?.click());

  document.querySelectorAll("[data-fov]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const wasActive = btn.classList.contains("active");
      document.querySelectorAll("[data-fov]").forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      const stop = btn.dataset.fov;
      if (stop === "0.6x") showFocalToast("14mm");
      else if (stop === "1x") {
        if (wasActive) focal1xStep = (focal1xStep + 1) % focal1xValues.length;
        const mm = focal1xValues[focal1xStep];
        btn.textContent = `1× (${mm}mm)`;
        showFocalToast(`${mm}mm`);
      } else if (stop === "2x") {
        if (wasActive) focal2xVal = focal2xVal === 46 ? 75 : 46;
        btn.textContent = `2× (${focal2xVal}mm)`;
        showFocalToast(`${focal2xVal}mm`);
      } else if (stop === "5x") showFocalToast("115mm");
      else if (stop === "10x") {
        if (wasActive) focal10xVal = focal10xVal === 10 ? 20 : 10;
        btn.textContent = `${focal10xVal}×`;
        showFocalToast(`${focal10xVal * 23}mm`);
      }
    });
  });

  document.querySelectorAll("[data-h-ratio]").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll("[data-h-ratio]").forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      const m = btn.dataset.hRatio;
      simVf.className = "sim-vf";
      if (m === "xpan") { simVf.classList.add("ratio-xpan"); simImg.src = "assets/samples/xpan-65-24.jpg"; }
      else if (m === "x2d-16-9") { simVf.classList.add("ratio-16-9"); simImg.src = "assets/samples/starburst.jpg"; }
      else { simImg.src = "assets/samples/x2d-4-3.jpg"; }
      updateSim();
    });
  });

  document.getElementById("btn-moss")?.addEventListener("click", (e) => {
    const on = simShell.classList.toggle("moss");
    e.currentTarget.classList.toggle("active", on);
  });
  document.getElementById("btn-hdr")?.addEventListener("click", (e) => {
    hdrOn = !hdrOn;
    e.currentTarget.classList.toggle("active", hdrOn);
    updateSim();
  });
  document.getElementById("btn-fr")?.addEventListener("click", (e) => {
    frOn = !frOn;
    e.currentTarget.classList.toggle("active", frOn);
    simFrBox.classList.toggle("visible", frOn);
    simFrTip.classList.toggle("visible", frOn);
  });
  document.getElementById("btn-star")?.addEventListener("click", (e) => {
    starLevel = (starLevel + 1) % 5;
    e.currentTarget.textContent = ["光圈关", "f/1.48 · 6道", "f/2.0 · 6道", "f/2.8 · 8道", "f/4.0 · 12道"][starLevel];
    e.currentTarget.classList.toggle("active", starLevel > 0);
    simStar.classList.toggle("visible", starLevel > 0);
    if (starLevel > 0) simImg.src = "assets/samples/starburst.jpg";
    updateSim();
  });

  // Magic-Wand tabs & beauty sliders
  const tabF = document.getElementById("tab-filter");
  const tabB = document.getElementById("tab-beauty");
  const panelF = document.getElementById("panel-filter");
  const panelB = document.getElementById("panel-beauty");
  tabF?.addEventListener("click", () => {
    tabF.classList.add("active"); tabB.classList.remove("active");
    panelF.style.display = "block"; panelB.style.display = "none";
  });
  tabB?.addEventListener("click", () => {
    tabB.classList.add("active"); tabF.classList.remove("active");
    panelB.style.display = "block"; panelF.style.display = "none";
  });
  ["b-smooth", "b-bright", "b-warm"].forEach((id) => {
    document.getElementById(id)?.addEventListener("input", updateSim);
  });

  shutterBtn?.addEventListener("click", () => {
    simVf.classList.add("negative-flash");
    setTimeout(() => simVf.classList.remove("negative-flash"), 140);
  });

  // Boot modals
  const bootModal = document.getElementById("boot-modal");
  const bootDot = document.getElementById("boot-dot");
  const bootTitle = document.getElementById("boot-title");
  document.getElementById("btn-boot-leica")?.addEventListener("click", () => {
    bootDot.className = "boot-dot";
    bootDot.textContent = "Leica";
    bootTitle.textContent = "L E I C A   K A M";
    bootModal.classList.add("open");
    setTimeout(() => bootModal.classList.remove("open"), 1700);
  });
  document.getElementById("btn-boot-x2d")?.addEventListener("click", () => {
    bootDot.className = "boot-dot hassle";
    bootDot.textContent = "H";
    bootTitle.textContent = "H A S S E L B L A D   X 2 D  II";
    bootModal.classList.add("open");
    setTimeout(() => bootModal.classList.remove("open"), 1700);
  });
  bootModal?.addEventListener("click", () => bootModal.classList.remove("open"));

  renderPresetButtons();
  updateSim();

  /* ---------- Post-Capture Editor Demo ---------- */
  const edBg = document.getElementById("ed-bg");
  const edFg = document.getElementById("ed-fg");
  const edFstop = document.getElementById("ed-fstop");
  const edFstopLabel = document.getElementById("ed-fstop-label");
  const edFstopOut = document.getElementById("ed-fstop-out");
  const edIdentity = document.getElementById("ed-identity");
  const edModelOut = document.getElementById("ed-model-out");
  const edMakeOut = document.getElementById("ed-make-out");
  const edM9Badge = document.getElementById("ed-m9-badge");
  const btnEdM9 = document.getElementById("btn-ed-m9");
  let edLens = "none";
  let edM9 = false;

  function updateEditor() {
    const f = Number(edFstop?.value || 2.0);
    const norm = Math.max(0, (16 - f) / (16 - 1.4));
    const blurPx = (14 * Math.pow(norm, 1.7)).toFixed(1);
    let tone = "";
    if (edM9) tone += "contrast(1.20) saturate(1.10) brightness(0.95) sepia(0.08) ";
    if (edLens === "35bw") tone += "grayscale(1) contrast(1.28) ";
    else if (edLens === "50swirl") tone += "contrast(1.08) saturate(1.06) ";
    else if (edLens === "75port") tone += "sepia(0.06) brightness(1.03) ";
    else if (edLens === "90soft") tone += "brightness(1.05) contrast(0.95) ";
    edBg.style.filter = `blur(${blurPx}px) ${tone}`.trim();
    edFg.style.filter = tone.trim() || "none";
    edFstopLabel.textContent = `f/${f.toFixed(1)}`;
    edFstopOut.textContent = `f/${f.toFixed(1)}`;
    edM9Badge.textContent = edM9 ? "M9 CCD 已增强" : "标准成片";
    edM9Badge.style.color = edM9 ? "#f4cf8d" : "#ffadb2";
  }

  edFstop?.addEventListener("input", updateEditor);
  document.querySelectorAll("[data-lens]").forEach((b) => {
    b.addEventListener("click", () => {
      document.querySelectorAll("[data-lens]").forEach((x) => x.classList.remove("active"));
      b.classList.add("active");
      edLens = b.dataset.lens;
      updateEditor();
    });
  });
  btnEdM9?.addEventListener("click", () => {
    edM9 = !edM9;
    btnEdM9.textContent = edM9 ? "取消「徕卡一瞬 M9」增强" : "一键启用「徕卡一瞬 M9」CCD 增强";
    updateEditor();
  });
  edIdentity?.addEventListener("change", () => {
    const [model, make] = edIdentity.value.split("|");
    edModelOut.textContent = model;
    edMakeOut.textContent = `Make: ${make} · Lens: Summilux-M 23mm`;
    const ft = document.getElementById("frame-title");
    if (ft && ft.textContent.includes("Leica")) ft.textContent = `● Leica  ·  ${model}`;
  });
  updateEditor();

  /* ---------- 16 Watermark Frames ---------- */
  const FRAMES = [
    { label: "徕卡经典白框", cls: "", title: "● Leica  ·  Xiaomi 17 Ultra by Leica", sub: "23mm  f/1.8  1/125s  ISO 100  ·  徕卡经典" },
    { label: "徕卡经典黑框", cls: "dark", title: "● Leica  ·  Xiaomi 17 Ultra by Leica", sub: "23mm  f/1.8  1/125s  ISO 100  ·  徕卡生动" },
    { label: "徕卡四边画框", cls: "", title: "L E I C A   O P T I C S", sub: "35mm  f/2.0  1/250s  ISO 80" },
    { label: "徕卡一瞬 M9", cls: "m9", title: "LEICA M9  ·  INSTANT CCD", sub: "26 / 12 / 21  ·  35mm  f/2.0  ISO 160" },
    { label: "LEITZ 暗金框", cls: "leitz", title: "LEITZ  WETZLAR  ·  EDITION", sub: "50mm  f/1.4  1/500s  ISO 100" },
    { label: "大头贴模板框", cls: "sticker", title: "RED DOT JOURNAL  ·  大头贴", sub: "LEICA BOOTH  ·  2026.12.21" },
    { label: "哈苏经典白框", cls: "", title: "HASSELBLAD   XPAN", sub: "24mm  f/1.8  1/125s  ISO 100  ·  哈苏电影" },
    { label: "XPAN 电影黑框", cls: "dark", title: "XPAN 65:24  ·  MOVIE FRAME", sub: "24mm  f/1.8  1/250s  ISO 64" },
    { label: "专业参数条", cls: "", title: "H  X2D II   |   HASSLE×LEICA", sub: "48mm  f/2.0  1/500s  ISO 100" },
    { label: "LUNA.4I 标志", cls: "leitz", title: "✦  L U N A . 4 I  ·  A I  H D R", sub: "XPAN  ·  24mm  f/1.8  ISO 100" },
    { label: "圣诞彩晕", cls: "noel-bokeh", title: "✦  NOEL BOKEH  ·  圣诞彩晕  ✦", sub: "24mm  f/1.48  ISO 200" },
    { label: "冬日落雪", cls: "noel-snow", title: "✦  WINTER SNOW  ·  冬日落雪  ✦", sub: "24mm  f/1.8  ISO 100" },
    { label: "松枝红果", cls: "noel-pine", title: "✦  PINE & BERRY  ·  松枝红果  ✦", sub: "48mm  f/2.0  ISO 80" },
    { label: "北欧红韵", cls: "noel-red", title: "✦  NORDIC NOEL  ·  北欧红韵  ✦", sub: "24mm  f/1.8  ISO 160" },
    { label: "星芒金夜", cls: "leitz", title: "✦  STARLIGHT  ·  星芒金夜  ✦", sub: "24mm  f/4.0  12 Rays" },
    { label: "无相框原图", cls: "none", title: "", sub: "" }
  ];

  const frameChips = document.getElementById("frame-chips");
  const frameCanvas = document.getElementById("frame-canvas");
  const frameTitle = document.getElementById("frame-title");
  const frameSub = document.getElementById("frame-sub");

  if (frameChips && frameCanvas) {
    FRAMES.forEach((f, idx) => {
      const b = document.createElement("button");
      b.className = "chip" + (idx === 0 ? " active" : "") + (idx >= 10 && idx <= 14 ? " gold" : "");
      b.textContent = f.label;
      b.addEventListener("click", () => {
        frameChips.querySelectorAll(".chip").forEach((c) => c.classList.remove("active"));
        b.classList.add("active");
        frameCanvas.className = "frame-canvas" + (f.cls ? " " + f.cls : "");
        frameTitle.textContent = f.title;
        frameSub.textContent = f.sub;
      });
      frameChips.appendChild(b);
    });
  }

  /* ---------- 13 Icons Switcher ---------- */
  const ICONS = [
    { file: "fusion-default.png", name: "双镜融合", group: "fusion", appName: "Hassle×Leica" },
    { file: "leica-classic.png", name: "经典黑", group: "leica", appName: "Leica Kam" },
    { file: "leica-red.png", name: "徕卡红", group: "leica", appName: "Leica Kam" },
    { file: "leica-silver.png", name: "M11 银铬", group: "leica", appName: "Leica Kam" },
    { file: "leica-safari.png", name: "军绿限量", group: "leica", appName: "Leica Kam" },
    { file: "leica-m9.png", name: "M9 钛灰", group: "leica", appName: "Leica Kam" },
    { file: "leica-noctilux.png", name: "夜神光圈", group: "leica", appName: "Leica Kam" },
    { file: "hassle-default.png", name: "哈苏默认", group: "hassle", appName: "Hassle×Leica" },
    { file: "noel-hat.png", name: "圣诞帽", group: "hassle", appName: "Hassle×Leica" },
    { file: "noel-snow.png", name: "落雪", group: "hassle", appName: "Hassle×Leica" },
    { file: "noel-pine.png", name: "松枝", group: "hassle", appName: "Hassle×Leica" },
    { file: "noel-red.png", name: "北欧红", group: "hassle", appName: "Hassle×Leica" },
    { file: "noel-laurel.png", name: "月桂", group: "hassle", appName: "Hassle×Leica" }
  ];

  const iconsGrid = document.getElementById("icons-grid");
  const hsIcon = document.getElementById("hs-active-icon");
  const hsCaption = document.getElementById("hs-caption");
  const hsAppName = document.getElementById("hs-app-name");

  function renderIcons(filter) {
    if (!iconsGrid) return;
    iconsGrid.innerHTML = "";
    const filtered = ICONS.filter((ic) => filter === "all" || ic.group === filter);
    filtered.forEach((ic, idx) => {
      const b = document.createElement("button");
      b.className = "icon-tile" + (idx === 0 ? " active" : "");
      b.innerHTML = `<img src="assets/icons/${ic.file}" alt="${ic.name}"><span>${ic.name}</span>`;
      b.addEventListener("click", () => {
        iconsGrid.querySelectorAll(".icon-tile").forEach((t) => t.classList.remove("active"));
        b.classList.add("active");
        if (hsIcon) hsIcon.src = `assets/icons/${ic.file}`;
        if (hsCaption) hsCaption.textContent = `当前主屏幕图标：${ic.name}`;
        if (hsAppName) hsAppName.textContent = ic.appName;
      });
      iconsGrid.appendChild(b);
    });
  }

  document.querySelectorAll("[data-icon-filter]").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll("[data-icon-filter]").forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      renderIcons(btn.dataset.iconFilter);
    });
  });
  renderIcons("all");

  /* ---------- Widgets Dark / Light Toggle ---------- */
  const widgetsGrid = document.getElementById("widgets-grid");
  document.querySelectorAll("[data-w-theme]").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll("[data-w-theme]").forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      widgetsGrid?.classList.toggle("light", btn.dataset.wTheme === "light");
    });
  });
})();
