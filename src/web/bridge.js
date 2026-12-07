// The apps window (Apps.ps1) hosts this page in WebView2. The page is the design preview itself, opened on its apps
// screen; this file swaps its made-up apps for this PC's (Install.ps1 -List) and follows the real install: Apps.ps1
// runs Install.ps1 and sends each app's state as Install.ps1 prints it.
// Messages from Apps.ps1: init, checked, app, done, logs. Without WebView2 (the preview in a browser) nothing here runs.
(() => {
  const wv = window.chrome && window.chrome.webview;
  if (!wv) return;
  const post = (m) => wv.postMessage(m);
  const R = { demo: false, auto: false, resume: false, display: false, list: null, run: [], restart: false, note: '' };
  const NV = 'NVIDIA sürücüsü';
  const DESC = { [NV]: 'Ekran kartı sürücüsü' };
  // NVIDIA's own icon, as its driver package shows it (72 px, like the other rows)
  APPICON.nvidia = 'data:image/png;base64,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';
  ICONKEY[NV] = 'nvidia';
  APPS.forEach((a) => { DESC[a.n] = a.d; });

  const css = document.createElement('style');
  css.textContent = `
    .aprow .stt.bad { color: #f0a29a; } .aprow .stt.bad .dt { background: #e05a4f; box-shadow: 0 0 6px rgba(224,90,79,.6); }
    .aploading { margin: auto; display: flex; flex-direction: column; align-items: center; gap: 14px; color: var(--mut); font-size: 13px; }
    #apdisp { padding-bottom: 2px; }
    .aploading i { width: 26px; height: 26px; border-radius: 50%; border: 2px solid rgba(255,255,255,.1); border-top-color: var(--acc); animation: rot .8s linear infinite; }`;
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
    if (r && r.st === 'reboot') return ['run', 'Yeniden başlatılıyor'];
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
  // until Apps.ps1 has read this PC (Install.ps1 -List, a few seconds): a short wait, never the preview's made-up apps
  function loading() {
    apRun = {}; apPhase = 'load'; apSel = new Set(); document.body.classList.remove('aprun');
    $('aptitle').textContent = 'Uygulamaların';
    $('apsub').textContent = 'Hepsi üreticinin sunucusundan iner; imzası tutmayan dosya çalıştırılmaz.';
    $('apright').innerHTML = '';
    $('aplist').innerHTML = '<div class="aploading"><i></i>Bu bilgisayardaki uygulamalar okunuyor…</div>';
    $('apcount').textContent = ''; $('apnote').textContent = '';
    $('apgotx').textContent = 'Kur'; $('apgo').classList.add('off');
    $('apbar').style.width = '0%';
    apMark(false);
  }
  const baseScreen = renderAppsScreen;
  renderAppsScreen = () => {
    if (R.demo) { baseScreen(); return; }
    if (!R.list) { loading(); return; }
    apRun = {}; apPhase = 'pick'; document.body.classList.remove('aprun');
    load(R.list);
    apSel = new Set(APPS.filter(needs).map((a) => a.n));
    $('aptitle').textContent = 'Uygulamaların';
    $('apsub').textContent = 'Hepsi üreticinin sunucusundan iner; imzası tutmayan dosya çalıştırılmaz.';
    // Ekran ayarları (NVIDIA only): the setup's display screen in its own window (Apps.ps1 starts Web.ps1 -Display)
    // Kayıtları gönder: this PC's cullewie logs to the developer (Send-Logs.ps1); the answer comes as a logs message
    $('apright').innerHTML = (R.demo ? '' : '<div class="rimbox go sm"><button class="inner" id="aplogs">Kayıtları gönder</button><div class="rimbg edge"></div></div>') + (R.display ? '<div class="rimbox go sm"><button class="inner" id="apdisp">Ekran ayarları</button><div class="rimbg edge"></div></div>' : '') + '<div class="rimbox go sm"><button class="inner" id="apcheck">Güncellemeleri denetle</button><div class="rimbg edge"></div></div>';
    if (!R.demo) $('aplogs').onclick = () => { const b = $('aplogs'); b.disabled = true; b.title = ''; b.textContent = 'Gönderiliyor…'; post({ cmd: 'logs' }); };
    $('apcheck').onclick = () => { $('apcheck').textContent = 'Denetleniyor…'; $('apcheck').disabled = true; post({ cmd: 'check' }); };
    if (R.display) $('apdisp').onclick = () => {
      const d = $('apdisp'); d.disabled = true; d.textContent = 'Açılıyor…'; post({ cmd: 'display' });
      setTimeout(() => { d.disabled = apPhase === 'run'; d.textContent = 'Ekran ayarları'; }, 4000);
    };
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
    const d = $('apdisp'); if (d) d.disabled = true;
    paint();
    post({ cmd: 'install', names: R.run });
  };
  function paint() {
    const total = R.run.length, done = R.run.filter((n) => ['ok', 'fail', 'reboot'].includes(apRun[n].st)).length;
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
    if (m.reboot) parts.push('NVIDIA sürücüsü indirildi. Bilgisayar birazdan güvenli modda yeniden başlayacak, eski sürücü orada kaldırılacak. Oturum açınca yeni sürücü kendiliğinden kurulur.');
    else if (m.restart) parts.push(m.why === 'nvidia' ? 'Sürücünün yüklenmesi için bilgisayarı yeniden başlat. Ekran ayarların açılışta yeniden yazılır.' : 'Yonga seti sürücüsü için bilgisayarı yeniden başlat.');
    else parts.push('Bilgisayarı yeniden başlatman gerekmiyor.');
    if (R.note) parts.push(R.note);
    $('apsub').textContent = parts.join(' ');
    if (m.reboot) { $('aptitle').textContent = 'Bilgisayar yeniden başlıyor'; $('apcount').textContent = 'Güvenli moda geçiliyor'; }
    else if (fails.length) $('aptitle').textContent = 'Uygulamalar kuruldu, bazıları kurulamadı';
    renderApps();
  }
  $('apgo').onclick = () => {
    if (apPhase === 'load') return;
    if (apPhase === 'pick' && apSel.size) apStart();
    else if (apPhase !== 'run') { if (R.demo) renderAppsScreen(); else post({ cmd: 'close' }); }
  };

  // ---- messages from Apps.ps1 ----
  const H = {
    init(m) {
      R.demo = !!m.demo; R.auto = !!m.auto; R.resume = !!m.resume; R.display = !!m.display;
      if (m.list) R.list = m.list;
      if (screen === 'apps') renderAppsScreen(); else show('apps');
      if (R.resume && !R.demo) { apSel = new Set([NV]); renderApps(); setTimeout(apStart, 900); }
      else if (R.auto && !R.demo && apSel.size) setTimeout(apStart, 900);
    },
    // DDU goes in first when the NVIDIA update needs it
    add(m) { if (!R.run.includes(m.name)) { R.run.unshift(m.name); apRun[m.name] = { st: 'q', p: 0 }; paint(); } },
    note(m) { R.note = m.text || ''; },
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
    logs(m) {
      const b = $('aplogs'); if (!b) return;
      b.textContent = m.ok ? 'Gönderildi' : 'Gönderilemedi';
      b.title = m.ok ? `Kayıt: ${m.id}` : (m.error || '');
      setTimeout(() => { b.textContent = 'Kayıtları gönder'; b.disabled = false; }, 6000);
    },
    done(m) { R.run.forEach((n) => { if (apRun[n] && !['ok', 'fail', 'reboot'].includes(apRun[n].st)) { apRun[n].st = 'fail'; apRun[n].detail = 'Kurulum yarıda kaldı.'; } }); finish(m); }
  };
  wv.addEventListener('message', (e) => { const m = e.data; if (m && H[m.type]) H[m.type](m); });
  show('apps');
  post({ cmd: 'hello' });
})();
