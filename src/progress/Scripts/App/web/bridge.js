// The app window (Web.ps1) hosts this page in WebView2. The page is the design preview itself; this file swaps its
// made-up data for this PC's and follows the real setup: Web.ps1 reads the run log and sends the steps, the page
// sends what the user picked. Messages from Web.ps1: init, checks, run, displayDone, summary, note.
// Without WebView2 (the preview in a browser) nothing here runs.
window.FAI = '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="8" fill="#e05a4f"/><path d="M5.4 5.4l5.2 5.2M10.6 5.4l-5.2 5.2" stroke="#1d0806" stroke-width="1.9" stroke-linecap="round"/></svg>';
(() => {
  const wv = window.chrome && window.chrome.webview;
  if (!wv) return;
  const post = (m) => wv.postMessage(m);
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const R = { demo: false, checks: false, live: false, busy: false, cur: 0, t0: 0, display: false, groups: null, note: '', kind: '' };

  // the green "done" flash lasts as long as the pill and the bar stay green: 1.95 s, all at once
  const css = document.createElement('style');
  css.textContent = `
    body.app .rimbox.flash .rimbg { animation: spin 4.8s linear infinite, okflash2 1.95s ease-in-out; }
    @keyframes okflash2 { 0%, 100% { filter: none; } 15.385%, 84.615% { filter: hue-rotate(var(--okrot, 95deg)) saturate(1.25) brightness(1.2); } }
    body.app .active.flash .prog b { background: #5fd08f; box-shadow: 0 0 8px rgba(95,208,143,.6); }
    .chk .s.fail { color: #e05a4f; }
    .chip.err { color: #f0a29a; border-color: rgba(224,90,79,.35); background: rgba(224,90,79,.07); }
    .pill.err { background: rgba(224,90,79,.07); border-color: rgba(224,90,79,.3); }
    .pill.err .shim { animation: none; background: none; color: #f0a29a; }
    .arow .cf { display: flex; gap: 10px; align-items: center; width: 100%; }
    .arow .cf .chip { white-space: nowrap; margin-right: auto; }
    #dnote { margin: 4px 0 0; color: var(--mut); font-size: 13px; }
    #dnote.ok { color: #9fd89f; } #dnote.bad { color: #f0a29a; }
    body.app #s-done .groups { margin: auto 0; }
    .dfoot { display: flex; justify-content: flex-end; }
    #dfin.off { opacity: .45; pointer-events: none; }`;
  document.head.appendChild(css);

  // ---- welcome: the checks run on this PC; one that fails keeps İleri closed ----
  const baseWelcome = renderWelcome;
  renderWelcome = () => { baseWelcome(); if (wpage === 1 && !R.checks) clearTimeout(chkTimer); };

  // ---- setup: the steps come from the run log ----
  const placeholder = () => [{ t: 'Hazırlanıyor', s: 'Kurulum başlıyor.', i: 'refresh', state: 'Run' }];
  function liveTick(now) {
    if (screen !== 'setup') return;
    const st = steps[idx];
    if (!(st && st.ask && !st.answered) && !finishing) {
      const pe = $('pct'), be = $('bar');
      if (pe && be) {
        // a step has no percent of its own: the bar creeps toward 92 % and fills when the log says the step passed
        const p = R.stopped ? 0 : Math.min(.92, 1 - Math.exp(-(now - R.t0) / 40000));
        be.style.width = (p * 100) + '%'; setDots(Math.min(14, Math.floor(p * 15))); setIcon(p);
        pe.textContent = '%' + Math.round(((idx + p) / Math.max(1, steps.length)) * 100);
      }
    }
    raf = requestAnimationFrame(liveTick);
  }
  // the next step comes in as the green ends: its card starts leaving 0.3 s before (advanceTo), the summary waits for the end
  function complete(then, early) {
    finishing = true;
    iconDone();
    const be = $('bar'); if (be) be.style.width = '100%';
    const pe = $('pct'); if (pe) pe.textContent = '%' + Math.round(((idx + 1) / Math.max(1, steps.length)) * 100);
    const ac = document.querySelector('.active'); ac.classList.remove('flash'); void ac.offsetWidth; ac.classList.add('flash');
    setTimeout(() => ac.classList.remove('flash'), FLASH);
    const pl = $('pill'); if (pl) pl.classList.add('ok');
    const tx = $('pilltx'); if (tx) tx.textContent = 'Tamamlandı';
    closeLog();
    setTimeout(then, early ? FLASH - FADE : FLASH);
  }
  function advanceTo(k) {
    $('abody').className = 'body-leave';
    setTimeout(() => { idx = k; finishing = false; R.busy = false; renderStep(false); R.t0 = performance.now(); paintStatus(); }, 300);
  }
  function paintStatus() {
    const m = R.lastRun; if (!m || finishing) return;
    const pl = $('pill'), tx = $('pilltx'); if (!pl || !tx) return;
    R.stopped = m.phase === 'stopped';
    pl.classList.toggle('err', R.stopped);
    tx.textContent = m.phase === 'restart' ? 'Yeniden başlatılıyor' : R.stopped ? 'Durdu' : 'Çalışıyor';
    const row = document.querySelector('#abody .arow'); if (!row) return;
    let chip = row.querySelector('.chip.err');
    if (m.banner) { if (!chip) { chip = document.createElement('div'); chip.className = 'chip err'; row.appendChild(chip); } chip.textContent = m.banner; }
    else if (chip) chip.remove();
  }
  const baseStart = startSetup;
  startSetup = () => {
    if (R.demo) { baseStart(); return; }
    idx = 0; finishing = false; logLines = []; logCount = 0; R.busy = false;
    $('loghead').classList.remove('idle');
    if (R.display) steps = [{ t: 'Ekran ayarları', s: '', i: 'monitor', ask: true }];
    else if (!R.live) steps = placeholder();
    else idx = R.cur;
    renderStep(true); R.t0 = performance.now(); paintStatus();
    cancelAnimationFrame(raf); raf = requestAnimationFrame(liveTick);
  };
  $('go').onclick = () => {
    if (R.demo) { show('setup'); return; }
    post({ cmd: 'start', mode });
    show('setup');
  };

  // ---- the display step: scaling and colour, written to the driver by Web.ps1 ----
  const baseFinishAsk = finishAsk;
  finishAsk = () => {
    if (R.demo || !R.display) { baseFinishAsk(); return; }
    const st = steps[idx];
    st.s = 'Ölçekleme ve renk ayarları ekran kartı sürücüsüne yazılıyor.';
    $('abody').className = 'body-leave';
    setTimeout(() => {
      st.answered = true; renderStep(false); R.t0 = performance.now();
      post({ cmd: 'display', mode: SCALE.findIndex((s) => s[0] === disp.mode), who: disp.who, b: disp.b, c: disp.c, g: disp.g, v: disp.v });
    }, 300);
  };
  // a new scaling can leave the screen black: it is undone unless kept within 15 seconds
  function askKeep() {
    finishing = true;
    const row = document.querySelector('#abody .arow'); if (!row) return;
    const tx = $('pilltx'); if (tx) tx.textContent = 'Görüntü düzgün mü?';
    const sub = document.querySelector('#abody .atext p'); if (sub) sub.textContent = 'Yeni ölçekleme uygulandı. Görüntü düzgünse Koru; değilse bekle, eski ayara döner.';
    const box = document.createElement('div'); box.className = 'cf';
    box.innerHTML = '<div class="chip" id="cfleft">15 sn içinde eski ayara dönülecek</div><button class="link" id="cfundo">Geri al</button>' +
      rim('go', 'Koru').replace('class="rimbox go"', 'class="rimbox go" id="cfkeep"');
    row.appendChild(box);
    let left = 15;
    const tm = setInterval(() => { left--; const e = $('cfleft'); if (e) e.textContent = left + ' sn içinde eski ayara dönülecek'; if (left <= 0) end(false); }, 1000);
    const end = (keep) => { clearInterval(tm); box.remove(); finishing = false; if (tx) tx.textContent = 'Çalışıyor'; post({ cmd: keep ? 'displayKeep' : 'displayUndo' }); };
    $('cfkeep').onclick = () => end(true);
    $('cfundo').onclick = () => end(false);
  }

  // ---- summary ----
  const baseSummary = summaryFor;
  summaryFor = (m) => R.groups || baseSummary(m);
  const baseDone = renderDone;
  renderDone = () => {
    baseDone();
    // the summary closes only with Bitir (it cleans the disk and restarts): no close button in the title bar
    const x = document.querySelectorAll('.title .wc span')[1]; if (x) x.style.visibility = 'hidden';
    const head = document.querySelector('#s-done .dhead');
    if (!$('dnote')) {
      head.children[1].insertAdjacentHTML('beforeend', '<p id="dnote"></p>');
      $('s-done').insertAdjacentHTML('beforeend', '<div class="dfoot">' + rim('go', 'Bitir').replace('class="rimbox go"', 'class="rimbox go" id="dfin"') + '</div>');
      $('dfin').onclick = () => { if (R.demo) return; $('dfin').classList.add('off'); post({ cmd: 'finish' }); };
    }
    setNote(R.note || 'Bilgisayar kullanıma hazır.', R.kind);
  };
  function setNote(text, kind) { const n = $('dnote'); if (n) { n.textContent = text; n.className = kind || ''; } }

  // ---- the pc screen's apps: this PC's state, read by Web.ps1 (the preview's made-up states are not shown) ----
  APPS.forEach((a) => { a.have = undefined; a.newest = undefined; });
  function setApps(list) {
    const rows = {}; (list || []).forEach((r) => { rows[r.Name] = r; });
    APPS.forEach((a) => { const r = rows[a.n]; a.have = r ? (r.Installed || null) : null; a.newest = undefined; a.skip = !r; });
    const none = !(list && list.length);
    $('pcapps').style.display = none ? 'none' : ''; $('pcappslbl').style.display = none ? 'none' : '';
    if (screen === 'pc') renderPc();
  }

  // ---- messages from Web.ps1 ----
  const H = {
    apps(m) { setApps(m.list); },
    init(m) {
      R.demo = !!m.demo;
      if (m.specs && m.specs.length) SPECS.splice(0, SPECS.length, ...m.specs);
      if (m.last) $('footnote').dataset.last = m.last;
      if (m.mode) mode = m.mode;
      if (m.mon) window.MON = m.mon;
      // an AMD card: AMD Software's rows and defaults, before the driver's values below
      if (m.gpu === 'amd' && typeof useAmd === 'function') useAmd();
      if (m.disp) Object.assign(disp, { mode: SCALE[m.disp.mode] ? SCALE[m.disp.mode][0] : disp.mode, who: m.disp.who, b: m.disp.b, c: m.disp.c, g: m.disp.g, v: m.disp.v });
      if (m.groups) R.groups = m.groups;
      if (m.screen === 'display') R.display = true;
      // -Display from cullewie's apps: the display step alone, with no setup around it
      if (m.alone) { window.ALONE = true; document.body.classList.add('alone'); }
      if (m.screen) show(m.screen === 'display' ? 'setup' : m.screen);
      else if (screen === 'pc') renderPc();
    },
    checks(m) {
      CHECKS.splice(0, CHECKS.length, ...m.list);
      R.checks = true;
      if (screen === 'welcome' && wpage === 1) renderWelcome();
    },
    run(m) {
      R.lastRun = m; R.cur = m.cur;
      if (m.groups) R.groups = m.groups;
      const p = document.querySelector('.loghead .path'); if (p && m.path) p.textContent = m.path;
      const list = m.steps.map((x) => ({ t: x.t, s: x.s, i: x.i, r: x.r, state: x.st }));
      if (screen !== 'setup' || R.display) return;
      if (!R.live) { R.live = true; steps = list; idx = m.cur; finishing = false; renderStep(false); R.t0 = performance.now(); }
      else if (list.length !== steps.length) { steps = list; if (!finishing) { idx = Math.min(idx, list.length - 1); renderStep(false); } }
      else list.forEach((x, k) => Object.assign(steps[k], x));
      (m.log || []).forEach((l) => addLog(esc(l), m.phase === 'restart' ? 'rst' : 'run'));
      paintStatus();
      if (R.busy || finishing) return;
      if (m.phase === 'finished') { R.busy = true; complete(() => show('done')); }
      else if (m.cur > idx) { R.busy = true; complete(() => advanceTo(R.cur), true); }
    },
    displayDone(m) {
      if (m.confirm) askKeep();
    },
    summary(m) {
      R.groups = m.groups; R.note = m.note || ''; R.kind = m.kind || '';
      complete(() => { R.display = false; show('done'); });
    },
    note(m) { R.note = m.text; R.kind = m.kind || ''; setNote(m.text, m.kind); }
  };
  wv.addEventListener('message', (e) => { const m = e.data; if (m && H[m.type]) H[m.type](m); });
  // the first screen comes with the page (boot=setup): the welcome never shows while Web.ps1 reads this PC for init
  const boot = new URLSearchParams(location.search).get('boot');
  if (boot) show(boot);
  post({ cmd: 'hello' });
})();
