// The apps window (Apps.ps1) hosts this page in WebView2. The page is the design preview itself, opened on its apps
// screen; this file swaps its made-up apps for this PC's (Install.ps1 -List) and follows the real install: Apps.ps1
// runs Install.ps1 and sends each app's state as Install.ps1 prints it.
// Messages from Apps.ps1: init, checked, app, done. Without WebView2 (the preview in a browser) nothing here runs.
(() => {
  const wv = window.chrome && window.chrome.webview;
  if (!wv) return;
  const post = (m) => wv.postMessage(m);
  const R = { demo: false, auto: false, list: null, run: [], restart: false };
  const DESC = {};
  APPS.forEach((a) => { DESC[a.n] = a.d; });

  const css = document.createElement('style');
  css.textContent = `
    .aprow .stt.bad { color: #f0a29a; } .aprow .stt.bad .dt { background: #e05a4f; box-shadow: 0 0 6px rgba(224,90,79,.6); }`;
  document.head.appendChild(css);

  // the rows: what Install.ps1 -List / -Check said about each app
  function load(list) {
    const rows = list.map((x) => ({
      n: x.Name, d: DESC[x.Name] || '', have: x.Installed || null, self: !x.Updates, mb: 0,
      // an app is offered when it is missing or a newer version was found
      newest: x.Newer && x.Newest ? x.Newest : null, err: x.Error || null
    }));
    APPS.splice(0, APPS.length, ...rows);
  }
  const baseState = apState;
  apState = (a) => {
    const r = apRun[a.n];
    if (r && r.st === 'fail') return ['bad', 'Hata'];
    if (r && r.st === 'dl') return ['run', 'İndiriliyor'];
    if (r && r.st === 'ok' && r.same) return ['ok', a.self ? 'Kurulu' : 'Güncel'];
    return baseState(a);
  };
  const baseRender = renderApps;
  renderApps = () => {
    baseRender();
    if (apPhase === 'pick') $('apnote').textContent = '';
    // a row's problem (a failed install, a page that could not be read) shows under its name
    document.querySelectorAll('.aprow').forEach((e) => {
      const a = APPS.find((x) => x.n === e.dataset.a), r = apRun[a.n], why = r && r.st === 'fail' ? r.detail : '';
      if (why) { const ds = e.querySelector('.ds'); if (ds) { ds.textContent = why; ds.title = why; } }
      if (r && r.st === 'fail') e.querySelector('.rb').style.width = '0%';
    });
    const fails = R.run.filter((n) => apRun[n] && apRun[n].st === 'fail').length;
    if (apPhase === 'done' && fails) $('apcount').textContent = fails + ' uygulama kurulamadı';
  };
  const baseScreen = renderAppsScreen;
  renderAppsScreen = () => {
    if (R.demo || !R.list) { baseScreen(); return; }
    apRun = {}; apPhase = 'pick'; document.body.classList.remove('aprun');
    load(R.list);
    apSel = new Set(APPS.filter(needs).map((a) => a.n));
    $('aptitle').textContent = 'Uygulamaların';
    $('apsub').textContent = 'Hepsi üreticinin sunucusundan iner; imzası tutmayan dosya çalıştırılmaz.';
    $('apright').innerHTML = '<button class="btn2" id="apcheck">Güncellemeleri denetle</button>';
    $('apcheck').onclick = () => { $('apcheck').textContent = 'Denetleniyor…'; $('apcheck').disabled = true; post({ cmd: 'check' }); };
    $('apbar').style.width = '0%';
    apMark(false); renderApps();
  };

  // ---- the install: one app after another, as Install.ps1 reports it ----
  apStart = () => {
    const list = APPS.filter((a) => apSel.has(a.n)); if (!list.length) return;
    apPhase = 'run'; document.body.classList.add('aprun');
    list.forEach((a) => { a.wasNew = !a.have; apRun[a.n] = { st: 'q', p: 0 }; });
    R.run = list.map((a) => a.n); R.restart = false;
    $('apgo').classList.add('off'); $('apgotx').textContent = 'Kuruluyor…';
    const c = $('apcheck'); if (c) c.disabled = true;
    paint();
    post({ cmd: 'install', names: R.run });
  };
  function paint() {
    const total = R.run.length, done = R.run.filter((n) => ['ok', 'fail'].includes(apRun[n].st)).length;
    const cur = R.run.find((n) => ['dl', 'in'].includes(apRun[n].st));
    const part = cur ? (apRun[cur].st === 'dl' ? .35 : .8) : 0;
    $('apbar').style.width = ((done + part) / Math.max(1, total) * 100) + '%';
    $('apcount').textContent = cur ? `${cur} ${apRun[cur].st === 'dl' ? 'indiriliyor' : 'kuruluyor'}` : done < total ? 'Hazırlanıyor' : 'Bitti';
    $('apnote').textContent = `${Math.min(done + 1, total)} / ${total}`;
    apUpdate(); renderApps();
  }
  function finish(m) {
    const list = APPS.filter((a) => R.run.includes(a.n));
    apFinish(list);
    const fails = R.run.filter((n) => apRun[n] && apRun[n].st === 'fail');
    const okCount = R.run.length - fails.length;
    const parts = [];
    if (okCount) parts.push(`${okCount} uygulama kuruldu ya da güncellendi.`);
    if (fails.length) parts.push(`Kurulamayan: ${fails.join(', ')}.`);
    parts.push(m.restart ? 'Yonga seti sürücüsü için bilgisayarı yeniden başlat.' : 'Bilgisayarı yeniden başlatman gerekmiyor.');
    $('apsub').textContent = parts.join(' ');
    if (fails.length) $('aptitle').textContent = 'Uygulamalar kuruldu, bazıları kurulamadı';
    renderApps();
  }
  $('apgo').onclick = () => {
    if (apPhase === 'pick' && apSel.size) apStart();
    else if (apPhase !== 'run') { if (R.demo) renderAppsScreen(); else post({ cmd: 'close' }); }
  };

  // ---- messages from Apps.ps1 ----
  const H = {
    init(m) {
      R.demo = !!m.demo; R.auto = !!m.auto;
      if (m.list) R.list = m.list;
      if (screen === 'apps') renderAppsScreen(); else show('apps');
      if (R.auto && !R.demo && apSel.size) setTimeout(apStart, 900);
    },
    checked(m) {
      if (m.list) R.list = m.list;
      if (apPhase === 'pick') renderAppsScreen();
      const bad = (m.list || []).filter((x) => x.Error).map((x) => x.Name);
      if (bad.length) $('apsub').textContent = `Denetlenemeyen: ${bad.join(', ')}. Üreticinin sayfası okunamadı.`;
    },
    app(m) {
      const r = apRun[m.name]; if (!r) return;
      const a = APPS.find((x) => x.n === m.name);
      r.st = m.st; r.detail = m.detail || '';
      if (m.st === 'ok') { r.same = m.same; if (m.detail) a.have = m.detail; }
      paint();
    },
    done(m) { R.run.forEach((n) => { if (apRun[n] && !['ok', 'fail'].includes(apRun[n].st)) { apRun[n].st = 'fail'; apRun[n].detail = 'Kurulum yarıda kaldı.'; } }); finish(m); }
  };
  wv.addEventListener('message', (e) => { const m = e.data; if (m && H[m.type]) H[m.type](m); });
  post({ cmd: 'hello' });
})();
