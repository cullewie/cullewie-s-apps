// The apps window (Apps.ps1) hosts this page in WebView2. The page is the design preview itself, opened on its apps
// screen; this file swaps its made-up apps for this PC's (Install.ps1 -List) and follows the real install: Apps.ps1
// runs Install.ps1 and sends each app's state as Install.ps1 prints it.
// Messages from Apps.ps1: init, checked, app, done. Without WebView2 (the preview in a browser) nothing here runs.
(() => {
  const wv = window.chrome && window.chrome.webview;
  if (!wv) return;
  const post = (m) => wv.postMessage(m);
  const R = { demo: false, auto: false, resume: false, display: false, list: null, run: [], restart: false, note: '', tema: false, color: '' };
  const NV = 'NVIDIA sürücüsü', CPU = 'CPU yamaları';
  const DESC = { [NV]: 'Ekran kartı sürücüsü', 'GPU OC': 'Ekran kartı hız aşırtması', [CPU]: 'Spectre ve Meltdown koruması' };
  // NVIDIA's own icon, as its driver package shows it (72 px, like the other rows)
  APPICON.nvidia = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAp4SURBVHhe7ZzZcxxXFcZb62jXjGaRZu0eSU6823Ecx7uJE++rFMeWjZ14txVbieRFsryjsjAFSYoKMSEBTNhxgEBCArJiIxLHjoGCh0AVRRXkPwgv8H6o77t9RxNp7JaCZySq+uGr8cz0dN/z63O/c+5tlY14PP6xaZr/isfjrtJkM/nYSCQS/7EsS0zTdJUmMEkkEv82bFp44ypNNpNPXEB3kAvIQS4gB7mAHOQCcpALyEEuIAe5gBzkAnKQC8hBLiAHuYAc5AJykAvIQWMCKBYxJVI7torHh48rk3IOKB5LyH1TozJtXlimPpx7TZsblqlzwmIl4yOClHNAdX5L1h+pkjM3Dem8mnuduGbIsXfyZPKDEYnWOcc7JoA2HK2Ssx8a0vVu7tX9W0OO/2acA3IzaIgw16NhU8JBS7xF9bL+aJX0fmTImQ8MgoJO31B3t6t/eFD3UuMGEKCEQ5bU1liEA2OevSwkj2yvkVWtXlm2xyfLdvtkZWu1NHVXyJMvlEjblQI5cd2QM7cMOfledmCNOSCUcEDB64xFdbL22WrZ/bJHjryZLyd/Z0jvXw1Zvs8rFUaDBKuSEqxOSq3PYumtb4zLA0vqZGWrV/ZfLubxpz9Q3jE00M+qMQNEMD5Lko0xZsneV4s5mHO/N+T8H9XrqfcNOfWeISsPesWqjzOrkg1xidSp3wIsPAr/RjuAjNv+lVLpHlBTcGiwn0U5B4RACKYhLiv2e6XtpwX0FABBpTr6qzx56qslsurpanl4dZBQYNKdV/Ol/Rf5cvjHhbLzayXMtFlLazk19bSsC1gSDlj8HFmI83ZfN6Szb3jgI1VOAcF0cfeXtPjl8E8K6R3adFu/V0SfuX96VMIhlSEI2F+uTLrnTwanELwG2UHfGTBk/7eL5XPbaggKxyfsVwTz6E4fS/T/kk05AYSsCXmT7Exx9wEEgeK1/Y0CWbqjhsfhGAwiFjWZCcgMf3lS1rVXycmBPDnyVh4HjanH7BhQUxCw4EGYYpxuUTN1zSlzwnLgcrGcvTU8+JEou4DMBDMG1QnZ0Xk1jybKynPTkJbecmmcGGMggIJpAiimFZeHVoRkXUeV7LpUIiv2eaVxckwmzoiy9Z+3PijN3RWEi/PgfICGDFvbXsVAcF3TVNmE160XywhptJUuq4BgoPX3xWicGBwCgSfgzgMYvkcg2pcmTI7JmrZqOfSjQmYYzPpLfzfoVd7iehV4rZky5ob7Y7L6UDXBI5NQvc7eNmTH86WEjGMBB7/DTWrqrmS2jabKZQ1QrS8p0+fX0Wt0eqOxA6QFTQEJVSft3sdkRVu+18fSjmNh1vCNttcLZP9lD8s8FovIBgBFZuIayDicB1nV+v0iZieug9/v+YaHlU9DwjUAdmOXgtQ5wkzKCiAMfP6GgDLI91UV0euahZv8DArHYcAw5d1f9zAomC6mzIHvFMmC5gD7HPQ+mGpd7+bL5i+UKxOHGduQ9HmSjXF56sUSnkND2n3JI/UT4py+OA6vgIxGExk6FEYm3XNAmC64WwdeK1J3yi6xuLvwBwSM43CxWY/USscvlY/gjmLqPX6qgpkV8qnmEZ6EMn/+D2r6wHcmz46wImpIsWiC1Q5dNryIgWG6fWjQuHmsPb5ARZJVTx/npHsOCEJQWBYQkH0hAGo6UUHv4DE+i+/hM8f71JTadrGM2YUM1MF/arHaN5hh+I7Gbhty04lK5UP9SoCz+nD1p+Dg3MhsTHMEPhRGJmUFEO48GkGslVBZ9IWOvp3HSqQqmykzF9dxsJh+SPm9rxTzt8hCfa5Mq3kEv6atSnwl9fQZmDK3Q+ArgHPbkE1nKjid9LlQKeeuDXIcyNSRNo9ZAQQhQ9CopWcRDHhdR6WEvOqu4u5+/sulqeCRRQubA5xeGTNID/q6wZ5o7rogoeoiwMy5bcjmnnKaM2FjunqTsvBxlTnpcPTajZ9lgJNVQPGo8qMDl4sGfeG6Icd+nScTZ0YYALJo2vwwMwjfYcBP/6CQJVoPJhMgwoDpDyhjxxTF75FFzScrUnC0hz22y8dzo0iwYNhTEO3H4s1+Ll/wHufIGSAGF7DkwUdrOTj2HraHbLtYysC5jvJZsupQNe88BoTvnzhXnlrh3wkQIdmlGpUSwS9HbxWwVCcexO8T0txdKafRTF4bBIms3nS6guYerEyyAqL/OvZ23rA+KauAIABAmcYd4kX71VRatNnP1EeWwZNwN88BUr+CtOFYJYOtKa3PDKhfZRzOe/C1YlZEXAtQQ76kTJoVYS+U8qY+tSwBoMd2qiY1GhnskTCWiTMisvl8hTJxG1LWAelU33XJkyr7uNvH3snn0wIO1K5aWMUjkzAoeAPMt3FSjHvSFz5Sn0E4D4I99MNCTh9cp87e+kAQS5+s4fl146inFJpWgNQ3ZuhYMTX9ZfUyZ1VIOvvy1NTPNiCux0IWA227UsjsQarDlzD3J0yKpVbfSHl4CL4jiJsILk/WH63kkmLrF8ukpbdM1rZXy5yVIXoVNtBQvuFnmM6pbQ5stvfZRnzDkC095WwaAXHYGOmZKouwvYJ1G9uA/lwAgrBo9Fsy5aGwdLxZkIIECNjmwKDSPQfBI1CY8MW/GbJ8r1fKjUbCQKOJu4yph/dWMiFz1wRlxwulhHHK3trQpo2smb8xkMqu9A4c4joQ144muKtw5K3BzMvJFEvJVAPBlsezP1fds24Qn/lZATe5dJPIjAqb/GzD8SquxdA9T5wZlUkPRNg/ofpg8Ylpxoy7MbicARgECuNFP4brYp8ofTwwcm60RUyZtyEo+75VnMq89B4pd4AgO5OwnsJGF/wG/oAmEXccSxEEhD4J0xKgsIrXJo9GE4PVHoWA8FtkGp544LO21wsJBlnJbZTI4BhRNSP2ZhwazMVb/LL3VQ/h3mnpkVtAkKkaRLxqv4EwEAT8zJVC7kGjV0IWeYsaaNK9f1HmnBIe/WBv6Zpa9bdcKJMFGwMs2QCgg2GVrFVQcD6s/AEc/offE8xdVva5BwRhjwabY7bfYMcPAetNL/wbDSVW+TBkBLT9uTI+6kE7sKWnjJ8t2VrDJyE034BdxcJq4w3v1e5igruK2H/a87KHGQvAd+uexx5QmtgwxhIq3V/xKHPVe9W3DGYOdhR9nnrVfQcHn2RgCuEVXqKFICZMjbJUY6t23zeLGai+AaPZLBsXgKB4zDbMsMnnXHhiseulEml/I58+BZOGF+EYwOHmPzbCLPUoCL9Z0lLD5nLXSx7pwDM1e8+bDxRHCWXcAdJKPV21PQQ9Ev7sBT1Qy4VyehZW6Vt7y2Tnix45+N0iwkDWadOmn2FNdRdfGY3GFaB0ARYqEHoe3UlrY9ZVB37F7ZJ7BCOTxi0grdRiVe8j51h6B2L8AqqxpKmrUnr+rNZfuRabx+uGTJk9TgFhmk2fF5ZFTwT4NCTnag5wmxatRKYF7lDlHBB7Jvyxgl9VsDERtm5H8PeJUO4B/Z/JBeQgF5CDXEAOcgE5yAXkIBeQg1xADnIBOcgF5CAXkINcQA5yATnIBeQgF5CDUoDc/+Qts9L/k7d/mqb5CWi5GpTN5B//BekIoiVkVgM4AAAAAElFTkSuQmCC';
  ICONKEY[NV] = ICONKEY['GPU OC'] = 'nvidia';
  APPICON.cpu = 'data:image/svg+xml,' + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="2 2 20 20" fill="none" stroke="#e6ecef" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">${I.cpu}</svg>`);
  ICONKEY[CPU] = 'cpu';
  // CPU yamaları is a switch: it can always be picked, is never picked by itself, and Kur changes it to the other state
  const cpuText = (state, end) => `${CPU} ${state === 'Kapalı' ? 'kapatıl' : 'açıl'}${end}`;
  APPS.forEach((a) => { DESC[a.n] = a.d; });

  const css = document.createElement('style');
  css.textContent = `
    .aprow .stt.bad { color: #f0a29a; } .aprow .stt.bad .dt { background: #e05a4f; box-shadow: 0 0 6px rgba(224,90,79,.6); }
    .aploading { margin: auto; display: flex; flex-direction: column; align-items: center; gap: 14px; color: var(--mut); font-size: 13px; }
    #apdisp { padding-bottom: 2px; }
    .aploading i { width: 26px; height: 26px; border-radius: 50%; border: 2px solid rgba(255,255,255,.1); border-top-color: var(--acc); animation: rot .8s linear infinite; }
    #s-apps { position: relative; }
    #pcview { position: absolute; inset: 0; padding: 0 26px 22px; display: none; flex-direction: column; gap: 14px; z-index: 5; }
    body.pcopen #pcview { display: flex; }
    body.pcopen #s-apps > :not(#pcview) { visibility: hidden; }
    #pcbody .specs > .spec { min-width: 0; }
    #pcbody { flex: 1; min-height: 0; overflow: auto; display: flex; flex-direction: column; gap: 10px; padding-right: 2px; }
    #pcbody > .lbl { margin: 10px 2px 0; display: flex; justify-content: space-between; gap: 12px; }
    #pcbody > .lbl:first-child { margin-top: 0; }
    #pcbody > .lbl i { font-style: normal; text-transform: none; letter-spacing: 0; color: var(--mut); }
    #pcbody .spec > div:last-child { min-width: 0; }
    #pcbody .spec .s { font-size: 11.5px; color: var(--mut); margin-top: 2px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .pcset { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; align-items: start; }
    .pcset .card { padding: 10px 14px; }
    .pcset h4 { font-size: 11.5px; color: var(--dim); font-weight: 600; margin-bottom: 2px; }
    .pcset .kv { display: flex; justify-content: space-between; gap: 12px; font-size: 12.5px; padding: 5px 0; }
    .pcset .kv + .kv { border-top: 1px solid var(--line); }
    .pcset .kv span { color: var(--mut); }
    .pcset .kv i { font-style: normal; font-family: "Cascadia Mono", Consolas, monospace; font-size: 12px; text-align: right; }
    .pcchk { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
    .pcchk .card { padding: 10px 14px; display: flex; align-items: center; gap: 12px; }
    .pcchk b { display: block; font-weight: 600; font-size: 13px; }
    .pcchk small { display: block; color: var(--mut); font-size: 12px; margin-top: 2px; }
    .pcchk .stt { margin-left: auto; display: flex; align-items: center; gap: 7px; font-size: 12.5px; color: var(--mut); white-space: nowrap; }
    #tmtick { display: none; flex: none; align-items: center; gap: 7px; font-size: 13px; color: var(--mut); cursor: pointer; white-space: nowrap; }
    #tmtick.on { display: flex; } #tmtick.off { opacity: .45; pointer-events: none; }
    #tmtick input { position: absolute; opacity: 0; pointer-events: none; }
    #tmtick i { width: 18px; height: 18px; border-radius: 5px; border: 1.5px solid rgba(255,255,255,.3); display: grid; place-items: center; transition: background .2s, border-color .2s; }
    #tmtick:hover i { border-color: rgba(255,255,255,.5); }
    #tmtick i svg { width: 12px; height: 12px; opacity: 0; transition: opacity .15s; }
    #tmtick input:checked + i { background: var(--acc); border-color: var(--acc); } #tmtick input:checked + i svg { opacity: 1; }
    #tmtick input:checked ~ span { color: var(--tx); }
    #tmtick input:focus-visible + i, .tmbox:focus-visible { outline: 2px solid var(--acc); outline-offset: 2px; }
    #tmview { position: absolute; inset: 0; padding: 0 26px 22px; display: none; flex-direction: column; gap: 14px; z-index: 5; }
    body.tmopen #tmview { display: flex; }
    body.tmopen #s-apps > :not(#tmview) { visibility: hidden; }
    #tmview > .ahd { min-height: 46px; }
    #tmbody { flex: 1; min-height: 0; display: grid; grid-template-columns: repeat(4, 1fr); gap: 14px; }
    .tmbox { position: relative; min-width: 0; overflow: hidden; border: 0; border-radius: 14px; background: #000; color: #fff; font: inherit; cursor: pointer; box-shadow: 0 0 0 1px rgba(255,255,255,.1); transition: box-shadow .2s; }
    .tmbox img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
    .tmbox span { position: absolute; left: 0; right: 0; bottom: 0; padding: 34px 14px 13px; text-align: left; font-size: 14px; font-weight: 600; background: linear-gradient(transparent, rgba(0,0,0,.88) 62%); }
    .tmbox:hover { box-shadow: 0 0 0 1px rgba(255,255,255,.35); }
    .tmbox.sel { box-shadow: 0 0 0 3px var(--c); }
    .aprow[data-a="Tema"] .aicon.off img { filter: drop-shadow(0 2px 4px rgba(0,0,0,.45)); opacity: 1; }
    #apright { flex: none; }`;
  document.head.appendChild(css);
  I.disk = '<rect x="3.5" y="6" width="17" height="12" rx="2"/><path d="M7 14.5h.01M10.5 14.5h6"/>';

  // ---- Bilgisayar: this PC (Apps.ps1 runs PcInfo.ps1); a value that could not be read is not shown ----
  const esc = (t) => String(t == null ? '' : t).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const btn = (id, t) => `<div class="rimbox go sm"><button class="inner" id="${id}">${t}</button><div class="rimbg edge"></div></div>`;
  const pcv = document.createElement('div');
  pcv.id = 'pcview';
  pcv.innerHTML = '<div class="ahd"><div><h1>Bilgisayarın</h1><div class="sub" id="pcsub">Okunuyor…</div></div><div class="ahr">' +
    btn('pcagain', 'Yenile') + btn('pcback', 'Uygulamalar') + '</div></div><div id="pcbody"></div>';
  $('s-apps').appendChild(pcv);
  let pcBusy = false, pcData;
  function pcLoad() {
    pcBusy = true; $('pcagain').disabled = true; $('pcagain').textContent = 'Okunuyor…';
    if (pcData === undefined) $('pcbody').innerHTML = '<div class="aploading"><i></i>Bu bilgisayar okunuyor…</div>';
    post({ cmd: 'pcinfo' });
  }
  function pcOpen() { document.body.classList.add('pcopen'); if (!pcBusy) pcLoad(); }
  $('pcback').onclick = () => document.body.classList.remove('pcopen');
  $('pcagain').onclick = () => { if (!pcBusy) pcLoad(); };
  const specs = (cells) => '<div class="specs">' + cells.map((c) => `<div class="card spec"><div class="ico">${ic(I[c.i] ? c.i : 'gear')}</div><div><div class="k">${esc(c.k)}</div><div class="v" title="${esc(c.v)}">${esc(c.v)}</div>${c.s ? `<div class="s" title="${esc(c.s)}">${esc(c.s)}</div>` : ''}</div></div>`).join('') + '</div>';
  function pcRender(d) {
    pcBusy = false; $('pcagain').disabled = false; $('pcagain').textContent = 'Yenile';
    if (!d) { if (!pcData) $('pcbody').innerHTML = '<div class="aploading">Bu bilgisayar okunamadı.</div>'; $('pcsub').textContent = 'Okunamadı; kayıtlar geliştiriciye gönderildi.'; return; }
    pcData = d;
    $('pcsub').textContent = d.last || 'Donanım, BIOS ve kurulumun yaptığı ayarlar, şu anki halleriyle.';
    let h = '';
    if (d.hw && d.hw.length) h += '<div class="lbl">Donanım</div>' + specs(d.hw);
    if (d.bios && d.bios.length) h += '<div class="lbl">BIOS</div>' + specs(d.bios);
    if (d.biosSet && d.biosSet.groups && d.biosSet.groups.length) {
      h += `<div class="lbl">BIOS ayarları<i>${esc(d.biosSet.title)}</i></div><div class="pcset">` +
        d.biosSet.groups.map((g) => `<div class="card"><h4>${esc(g.g)}</h4>` + g.rows.map((r) => `<div class="kv"><span>${esc(r.k)}</span><i>${esc(r.v)}</i></div>`).join('') + '</div>').join('') + '</div>';
    }
    if (d.checks && d.checks.length) {
      h += '<div class="lbl">Kurulumun ayarları</div><div class="pcchk">' + d.checks.map((c) =>
        `<div class="card"><div><b>${esc(c.n)}</b>${c.d ? `<small>${esc(c.d)}</small>` : ''}</div><span class="stt ${c.kind === 'ok' ? 'ok' : c.kind === 'warn' ? 'warn' : ''}"><i class="dt"></i>${esc(c.v)}</span></div>`).join('') + '</div>';
    }
    $('pcbody').innerHTML = h || '<div class="aploading">Bu bilgisayar okunamadı.</div>';
  }
  // the header: Bilgisayar and Ekran ayarları are always there (Ekran ayarları opens something only with an NVIDIA or AMD card)
  function headButtons(extra) {
    $('apright').innerHTML = btn('appc', 'Bilgisayar') + btn('apdisp', 'Ekran ayarları') + extra;
    $('appc').onclick = pcOpen;
    $('apdisp').onclick = () => {
      const d = $('apdisp');
      if (!R.display) { d.textContent = 'NVIDIA ya da AMD ekran kartı gerekli'; setTimeout(() => { d.textContent = 'Ekran ayarları'; }, 3000); return; }
      d.disabled = true; d.textContent = 'Açılıyor…'; post({ cmd: 'display' });
      setTimeout(() => { d.disabled = apPhase === 'run'; d.textContent = 'Ekran ayarları'; }, 4000);
    };
  }

  // ---- Tema: the tick at the top right; when it is on, the next screen asks for a colour, and Theme.ps1 installs that
  // colour's desktop, lock screen and account picture, before the picked apps ----
  const TEMA = 'Tema';
  const COLORS = [['turuncu', 'Turuncu', '#FE6B00'], ['turkuaz', 'Turkuaz', '#12B5C4'], ['su-yesili', 'Su yeşili', '#6FCBAB'], ['koyu-yesil', 'Koyu yeşil', '#1C7A4B']];
  ICONKEY[TEMA] = 'tema';
  // the row's icon: the logo in the chosen colour, in colour from the start (an app's icon is grey until it is installed)
  const temaIcon = (c) => 'data:image/svg+xml,' + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96"><rect x="1" y="1" width="94" height="94" rx="25" fill="#000" stroke="#fff" stroke-opacity=".14" stroke-width="2"/><g fill="${c}" transform="translate(48 51) scale(.8) translate(-44.75 -53)"><path d="M8 16 L78.9 16 L53.41 28 L28 28 L33.39 37.43 L22.4 42.6 Z"/><path d="M81.5 28 L48 90 L28.1 53.2 L39.36 47.88 L48 63 L63.02 36.72 Z"/></g></svg>`);
  const tick = document.createElement('label');
  tick.id = 'tmtick';
  tick.innerHTML = `<input type="checkbox" id="tmon"><i>${TICKSVG}</i><span>${TEMA}</span>`;
  $('apright').after(tick);
  function temaTick(on) { R.tema = on; $('tmon').checked = on; }
  $('tmon').onchange = () => { R.tema = $('tmon').checked; renderApps(); };
  const tmv = document.createElement('div');
  tmv.id = 'tmview';
  tmv.innerHTML = '<div class="ahd"><div><h1>Renk seç</h1></div><div class="ahr">' + btn('tmback', 'Geri') + '</div></div><div id="tmbody">' +
    COLORS.map(([id, name, c]) => `<button class="tmbox" data-c="${id}" style="--c:${c}"><img src="tema-${id}.jpg" alt=""><span>${name}</span></button>`).join('') +
    '</div><div class="card apfoot"><div class="apsum"><b id="tmname"></b></div><div class="rimbox go" id="tmgo"><div class="rimbg glow"></div><div class="inner">Kur</div><div class="rimbg edge"></div></div></div>';
  $('s-apps').appendChild(tmv);
  function temaPick(id) {
    R.color = id;
    tmv.querySelectorAll('.tmbox').forEach((b) => b.classList.toggle('sel', b.dataset.c === id));
    $('tmname').textContent = id ? COLORS.find((c) => c[0] === id)[1] : '';
    $('tmgo').classList.toggle('off', !id);
  }
  tmv.querySelectorAll('.tmbox').forEach((b) => { b.onclick = () => temaPick(b.dataset.c); });
  $('tmback').onclick = () => { temaPick(''); document.body.classList.remove('tmopen'); };
  $('tmgo').onclick = () => {
    if (!R.color) return;
    document.body.classList.remove('tmopen');
    // the theme is a row of its own, first in the list
    const at = APPS.findIndex((a) => a.n === TEMA); if (at >= 0) APPS.splice(at, 1);
    delete apRun[TEMA];
    const [, name, hex] = COLORS.find((c) => c[0] === R.color);
    APPICON.tema = temaIcon(hex);
    APPS.unshift({ n: TEMA, d: name, have: null, self: true, mb: 0, newest: null, err: null });
    apSel.add(TEMA);
    $('aptitle').textContent = 'Uygulamaların'; $('apsub').textContent = ''; apMark(false);
    apStart();
  };

  // the rows: what Install.ps1 -List / -Check said about each app
  function load(list) {
    const rows = list.map((x) => ({
      n: x.Name, d: DESC[x.Name] || '', have: x.Installed || null, self: !x.Updates, mb: 0,
      // an app is offered when it is missing or a newer version was found
      newest: x.To || (x.Newer && x.Newest ? x.Newest : null), to: x.To || null, err: x.Error || null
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
    if (a.to && !r) return ['', 'İsteğe bağlı'];
    if (a.to && r.st === 'ok') return ['ok', a.have === 'Kapalı' ? 'Kapatıldı' : 'Açıldı'];
    return baseState(a);
  };
  const baseRender = renderApps;
  renderApps = () => {
    baseRender();
    if (apPhase === 'pick') $('apnote').textContent = '';
    const cpu = APPS.find((a) => a.to && apSel.has(a.n));
    if (apPhase === 'pick' && cpu) $('apcount').textContent = (apSel.size > 1 ? `${apSel.size - 1} uygulama seçili, ` : '') + cpuText(cpu.to, 'acak');
    // after the setup (-Auto) the apps are optional: with nothing picked the big button skips them
    if (R.auto && apPhase === 'pick' && !apSel.size) $('apgotx').textContent = 'Geç';
    // with the Tema tick on, the big button opens the colours
    if (apPhase === 'done') $('apgotx').textContent = 'Kapat';
    if (R.tema && (apPhase === 'pick' || apPhase === 'done')) $('apgotx').textContent = 'Devam';
    tick.classList.toggle('off', apPhase === 'run');
    // a row's problem (a failed install, a page that could not be read) shows under its name
    document.querySelectorAll('.aprow').forEach((e) => {
      const a = APPS.find((x) => x.n === e.dataset.a), r = apRun[a.n], why = r && r.st === 'fail' ? r.detail : '';
      if (why) { const ds = e.querySelector('.ds'); if (ds) { ds.textContent = why; ds.title = why; } }
      if (r && r.st === 'fail') e.querySelector('.rb').style.width = '0%';
      if (a.to && !apSel.has(a.n)) e.querySelector('.vr').textContent = a.have;
    });
    const fails = R.run.filter((n) => apRun[n] && apRun[n].st === 'fail'), apps = fails.filter((n) => n !== TEMA).length;
    if (apPhase === 'done' && fails.length) $('apcount').textContent = (apps ? apps + ' uygulama' : TEMA) + ' kurulamadı';
  };
  // until Apps.ps1 has read this PC (Install.ps1 -List, a few seconds): a short wait, never the preview's made-up apps
  function loading() {
    apRun = {}; apPhase = 'load'; apSel = new Set(); document.body.classList.remove('aprun');
    $('aptitle').textContent = 'Uygulamaların';
    $('apsub').textContent = 'Hepsi üreticinin sunucusundan iner; imzası tutmayan dosya çalıştırılmaz.';
    headButtons('');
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
    apSel = new Set(APPS.filter((a) => needs(a) && !a.to).map((a) => a.n));
    temaPick('');
    $('aptitle').textContent = 'Uygulamaların';
    $('apsub').textContent = R.auto
      ? 'İsteğe bağlı: kurmak istediklerini seç ve Kur\'a bas. İstemezsen Geç\'e bas, kurulumun özeti açılır.'
      : 'Hepsi üreticinin sunucusundan iner; imzası tutmayan dosya çalıştırılmaz.';
    // Ekran ayarları: the setup's display screen in its own window (Apps.ps1 starts Web.ps1 -Display)
    headButtons(btn('apcheck', 'Güncellemeleri denetle') + (R.auto ? btn('apskip', 'Geç') : ''));
    if (R.auto) $('apskip').onclick = () => post({ cmd: 'close' });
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
    const d = $('apdisp'); if (d) d.disabled = true;
    paint();
    post({ cmd: 'install', names: R.run.filter((n) => n !== TEMA), theme: R.run.includes(TEMA) ? R.color : '' });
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
    temaTick(false); temaPick('');
    apFinish(list);
    headButtons($('apright').innerHTML);
    const cpu = list.find((a) => a.to), cpuEnd = cpu && (apRun[CPU].st === 'fail' ? cpuText(cpu.to, 'amadı') : cpuText(cpu.have, 'dı'));
    const fails = R.run.filter((n) => n !== CPU && apRun[n] && apRun[n].st === 'fail');
    const okCount = R.run.filter((n) => n !== TEMA && n !== CPU && !fails.includes(n)).length;
    const parts = [];
    if (R.run.includes(TEMA) && !fails.includes(TEMA)) parts.push('Tema kuruldu.');
    if (okCount) parts.push(`${okCount} uygulama kuruldu ya da güncellendi.`);
    if (fails.length) parts.push(`Kurulamayan: ${fails.join(', ')}.`);
    if (cpu) parts.push(cpuEnd + '.');
    if (m.reboot) parts.push('NVIDIA sürücüsü indirildi. Bilgisayar birazdan güvenli modda yeniden başlayacak, eski sürücü orada kaldırılacak. Oturum açınca yeni sürücü kendiliğinden kurulur.');
    else if (m.restart) parts.push(m.why === 'nvidia' ? 'Sürücünün yüklenmesi için bilgisayarı yeniden başlat. Ekran ayarların açılışta yeniden yazılır.' : 'Kurulumu tamamlamak için bilgisayarı yeniden başlat.');
    else parts.push('Bilgisayarı yeniden başlatman gerekmiyor.');
    if (R.note) parts.push(R.note);
    $('apsub').textContent = parts.join(' ');
    if (m.reboot) { $('aptitle').textContent = 'Bilgisayar yeniden başlıyor'; $('apcount').textContent = 'Güvenli moda geçiliyor'; }
    else if (R.run.length === 1 && R.run[0] === TEMA) $('aptitle').textContent = fails.length ? 'Tema kurulamadı' : 'Tema hazır';
    else if (R.run.length === 1 && cpu) $('aptitle').textContent = cpuEnd;
    else if (fails.length) $('aptitle').textContent = 'Uygulamalar kuruldu, bazıları kurulamadı';
    renderApps();
  }
  $('apgo').onclick = () => {
    if (apPhase === 'load') return;
    if (R.tema && apPhase !== 'run') document.body.classList.add('tmopen');
    else if (apPhase === 'pick' && apSel.size) apStart();
    else if (apPhase !== 'run') { if (R.demo) renderAppsScreen(); else post({ cmd: 'close' }); }
  };

  // ---- messages from Apps.ps1 ----
  const H = {
    init(m) {
      R.demo = !!m.demo; R.auto = !!m.auto; R.resume = !!m.resume; R.display = !!m.display;
      if (m.list) R.list = m.list;
      tick.classList.toggle('on', !R.demo && !R.resume);
      if (screen === 'apps') renderAppsScreen(); else show('apps');
      if (R.resume && !R.demo) { apSel = new Set([NV]); renderApps(); setTimeout(apStart, 900); }
      // after the setup (-Auto) nothing starts by itself: the apps are optional, the user picks them or skips
    },
    // DDU goes in first when the NVIDIA update needs it
    add(m) { if (!R.run.includes(m.name)) { R.run.unshift(m.name); apRun[m.name] = { st: 'q', p: 0 }; paint(); } },
    note(m) { R.note = m.text || ''; },
    pcinfo(m) { pcRender(m.data); },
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
    done(m) { R.run.forEach((n) => { if (apRun[n] && !['ok', 'fail', 'reboot'].includes(apRun[n].st)) { apRun[n].st = 'fail'; apRun[n].detail = 'Kurulum yarıda kaldı.'; } }); finish(m); }
  };
  wv.addEventListener('message', (e) => { const m = e.data; if (m && H[m.type]) H[m.type](m); });
  show('apps');
  post({ cmd: 'hello' });
})();
