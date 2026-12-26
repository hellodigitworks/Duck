/* "Report a problem", and a quiet note to us when a page breaks or something in it fails.
   One file, the same in every app. The original lives in the hdwOS repository,
   supabase/functions/app-report/client/report.js. Change it there, then copy it.

   <script src="/report.js" defer data-report-app="bundle"
           data-live="bundle.hellodigitworks.com" data-version="1.0.3"></script>

   Any element with data-report opens the box. HDWReport.open() does the same.

   data-live     the real addresses, comma separated. Anywhere else nothing is sent.
   data-crashes  "send" files a crash by itself. "ask" sends nothing until the person
                 taps Report, for the apps that promise nothing leaves the device.

   What it notices by itself: a crash, a save or load our server failed, a file of ours that
   is missing, a page that stays blank, a button tapped three times with nothing happening.
   The apps that ask first leave out the last one and the saves: they have no server.

   What a crash carries: the error's own words with anything quoted, emailed or numbered
   taken out, the file and line, the page's path, the kind of browser. Never what was typed. */
(function () {
  'use strict';
  var tag = document.querySelector('script[data-report-app]');
  if (!tag || window.HDWReport) return;
  var DOOR = 'https://iyshopurythrnmdeekmd.supabase.co/functions/v1/app-report';
  var app = tag.getAttribute('data-report-app');
  var asks = tag.getAttribute('data-crashes') === 'ask';
  var hosts = (tag.getAttribute('data-live') || '').split(',').map(function (h) { return h.trim(); });
  var live = hosts.indexOf(location.hostname) > -1 && !navigator.webdriver;
  var MAX = 8, sent = 0, seen = {}, asked = false;
  var send = window.fetch && window.fetch.bind(window);

  // An order number or a private code in the address stays out of the report.
  function safe(path) {
    return path.split('/').map(function (s) {
      return (s.length > 24 && !/\.[a-z0-9]{2,5}$/i.test(s)) || /\d{4,}/.test(s) || /[@+%]/.test(s) ? '…' : s;
    }).join('/').slice(0, 200);
  }
  function page() { return safe(location.pathname); }

  function post(body) {
    body.app = app; body.version = tag.getAttribute('data-version') || ''; body.page = page();
    return send(DOOR, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body), keepalive: true, credentials: 'omit', referrerPolicy: 'origin'
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (d) {
        if (!r.ok) throw new Error(d.error || '');
        return d;
      });
    });
  }

  /* ---- crashes ---- */
  var NOISE = ['resizeobserver loop', 'script error', 'aborted', 'aborterror', 'load failed', 'networkerror',
    'failed to fetch', 'importing a module script failed', 'dynamically imported module', 'notallowederror',
    'transition was', 'picture-in-picture', 'quota'];

  function clean(s) {
    return String(s || '')
      .replace(/"[^"]*"/g, '"…"').replace(/“[^”]*”/g, '“…”').replace(/`[^`]*`/g, '`…`')
      .replace(/'[^']{25,}'/g, "'…'")
      .replace(/\S+@\S+/g, '…').replace(/[?#]\S+/g, '').replace(/\d{5,}/g, '…')
      .replace(/\s+/g, ' ').trim().slice(0, 240);
  }

  function browser() {
    var u = navigator.userAgent || '';
    var b = /Edg\//.test(u) ? 'Edge' : /Firefox|FxiOS/.test(u) ? 'Firefox' : /Chrome|CriOS/.test(u) ? 'Chrome' : /Safari/.test(u) ? 'Safari' : 'Browser';
    return b + ' on ' + (/iPhone/.test(u) ? 'iPhone' : /iPad/.test(u) ? 'iPad' : /Android/.test(u) ? 'Android' : /Mac/.test(u) ? 'Mac' : /Windows/.test(u) ? 'Windows' : 'another device');
  }

  // Only our own files. A browser add-on breaking on our page is not ours to fix.
  function placeIn(stack) {
    var at = String(stack || '').match(/https?:\/\/[^\s)]+:\d+/g) || [];
    for (var i = 0; i < at.length; i++) if (at[i].indexOf(location.origin + '/') === 0) return at[i];
    return '';
  }

  function crash(name, message, place) {
    var raw = (name + ' ' + message).toLowerCase();
    for (var i = 0; i < NOISE.length; i++) if (raw.indexOf(NOISE[i]) > -1) return;
    if (!place) return;
    file('The page broke: ' + (clean(message) || name || 'no message'), place.replace(location.origin, '').replace(/\?[^:]*/, ''));
  }

  // The same thing is told once a visit. The inbox counts the rest.
  function file(what, where) {
    var text = what + ' (' + where.slice(0, 120) + ', ' + browser() + ')';
    if (seen[text] || sent >= MAX) return;
    seen[text] = 1; sent++;
    api.last = text;
    if (asks) { if (!asked) { asked = true; ask(text); } return; }
    if (live && send) post({ kind: 'crash', text: text }).catch(function () { /* offline or full: the next visit tells us */ });
  }

  window.addEventListener('error', function (e) {
    if (!e.message) return;
    var file = e.filename || '';
    crash((e.error && e.error.name) || '', e.message, file.indexOf(location.origin + '/') === 0 ? file + ':' + e.lineno : '');
  });
  window.addEventListener('unhandledrejection', function (e) {
    var r = e.reason;
    if (r && r.stack) crash(r.name || '', r.message, placeIn(r.stack));
  });

  /* ---- things that fail without a crash ---- */
  // Ours: this address, its sister addresses, and our database.
  function ours(host) {
    var end = location.hostname.split('.').slice(-2).join('.');
    return host === location.hostname || /\.supabase\.co$/.test(host)
      || (end !== 'pages.dev' && end.indexOf('.') > 0 && (host === end || host.slice(-end.length - 1) === '.' + end));
  }
  var calls = 0, opened = 0;

  // A save or load our server failed. The page gets the very same answer, untouched: this only looks.
  // A wrong password, a refused code or a form sent back with a reason is the app working.
  function failed(url, method, status) {
    var db = /\.supabase\.co$/.test(url.hostname);
    if (!ours(url.hostname) || url.pathname.indexOf('/auth/v1/') === 0 || url.href.indexOf(DOOR) === 0) return;
    if (status >= 500 || (db && (status === 400 || status === 404 || status === 409)) || (!db && status === 405)) {
      file('Did not work: ' + method + ' ' + safe(url.pathname) + ' answered ' + status, page());
    }
  }
  if (send && !asks) {
    window.fetch = function (input, init) {
      calls++;
      var out = send(input, init);
      try {
        var url = new URL(typeof input === 'string' ? input : (input && input.url) || String(input), location.href);
        var method = String((init && init.method) || (input && input.method) || 'GET').toUpperCase();
        out.then(function (res) { if (!res.ok && res.status) failed(url, method, res.status); }, function () { /* offline: the page says so itself */ });
      } catch (e) { /* an address we cannot read is the page's own business */ }
      return out;
    };
  }

  // A picture, script or style of ours that is gone. Asked for again first, so a dropped line is not a fault.
  window.addEventListener('error', function (e) {
    var el = e.target, src = el && el !== window && (el.currentSrc || el.src || el.href);
    if (!src || typeof src !== 'string' || !send || navigator.onLine === false) return;
    var url;
    try { url = new URL(src, location.href); } catch (_) { return; }
    if (url.origin !== location.origin) return;
    send(url.href, { method: 'HEAD', cache: 'no-store' }).then(function (res) {
      if (res.status === 404 || res.status === 410 || res.status >= 500) file('A file is missing: ' + safe(url.pathname) + ' answered ' + res.status, page());
    }, function () { /* offline */ });
  }, true);

  // Nothing to see long after it loaded, or only the app's name still waiting.
  function blank() {
    var b = document.body;
    if (!b || document.hidden || b.innerText.trim().length > 12) return;
    var things = b.querySelectorAll('img,svg,canvas,video,iframe,input,button');
    for (var i = 0; i < things.length; i++) if (things[i].getClientRects().length) return;
    file('The page stayed blank', page());
  }
  window.addEventListener('load', function () { setTimeout(blank, 8000); });

  // A button tapped three times with nothing happening. Told by its name in the code, never by its
  // words, which can be a guest's or an order's. The doubt goes to the button: a new tab, a file or
  // date picker, a share sheet, a scroll or any change on the page counts as an answer.
  function button(el) {
    for (var n = el, i = 0; n && n !== document && i < 5; n = n.parentElement, i++) {
      if (!n.matches) return null;
      if (n.matches('a[href]:not([href^="#"]),label,select,input:not([type=button]):not([type=submit]),[aria-selected=true],[aria-current]:not([aria-current=false]),.active')) return null;
      if (n.matches('button,summary,[role=button],input')) return n;
    }
    return null;
  }
  function called(el) {
    var s = el.tagName.toLowerCase() + (el.id ? '#' + el.id : '');
    if (typeof el.className === 'string' && el.className.trim()) s += '.' + el.className.trim().split(/\s+/).slice(0, 2).join('.');
    for (var i = 0; i < el.attributes.length; i++) if (el.attributes[i].name.indexOf('data-') === 0) s += ' ' + el.attributes[i].name;
    return s.replace(/\d{4,}/g, '…').slice(0, 120);
  }
  function counts(owner, name) {
    var real = owner && owner[name];
    if (typeof real === 'function') try { owner[name] = function () { opened++; return real.apply(this, arguments); }; } catch (e) { /* locked by the browser */ }
  }
  if (!asks) {
    counts(window, 'open'); counts(window, 'print'); counts(navigator, 'share');
    counts(window.HTMLInputElement && HTMLInputElement.prototype, 'showPicker');
    counts(navigator.clipboard, 'writeText');
    var taps = new WeakMap();
    document.addEventListener('click', function (e) {
      if (e.target && e.target.type === 'file') opened++;
      var el = button(e.target);
      if (!el || document.hidden) return;
      var t = taps.get(el);
      if (t) { t.n++; clearTimeout(t.end); }
      else {
        t = { n: 1, moved: false, calls: calls, opened: opened };
        t.look = new MutationObserver(function () { t.moved = true; });
        t.look.observe(document.documentElement, { childList: true, subtree: true, attributes: true, characterData: true });
        t.went = function () { t.moved = true; };
        ['scroll', 'focusin', 'play'].forEach(function (k) { document.addEventListener(k, t.went, true); });
        ['beforeunload', 'hashchange', 'popstate', 'blur'].forEach(function (k) { window.addEventListener(k, t.went); });
        taps.set(el, t);
      }
      t.end = setTimeout(function () {
        t.look.disconnect(); taps.delete(el);
        ['scroll', 'focusin', 'play'].forEach(function (k) { document.removeEventListener(k, t.went, true); });
        ['beforeunload', 'hashchange', 'popstate', 'blur'].forEach(function (k) { window.removeEventListener(k, t.went); });
        if (t.n >= 3 && !t.moved && calls === t.calls && opened === t.opened && !document.hidden && el.isConnected) {
          file('A button did nothing, tapped ' + (t.n > 5 ? 'many' : 'a few') + ' times: ' + called(el), page());
        }
      }, 3000);
    }, true);
  }

  /* ---- the box ---- */
  var CSS = ':host{all:initial;font-family:inherit}'
    + '*{box-sizing:border-box;font:inherit;-webkit-tap-highlight-color:transparent}'
    + 'dialog{position:fixed;inset:0;width:100%;height:100%;max-width:none;max-height:none;margin:0;padding:0;border:0;background:none;color:var(--ink);display:none;font-family:var(--font);font-size:14px;line-height:1.4;outline:none}'
    + 'dialog[open]{display:grid;place-items:center}'
    + 'dialog::backdrop{background:none}'
    + '.scrim{position:absolute;inset:0;background:rgba(0,0,0,.4);opacity:0;transition:opacity .22s ease}'
    + 'form{position:relative;width:min(400px,calc(100% - 32px));background:var(--bg);border-radius:14px;padding:16px;display:grid;gap:12px;opacity:0;transform:scale(.98);transition:opacity .2s ease,transform .22s cubic-bezier(.2,.8,.2,1);box-shadow:0 12px 40px rgba(0,0,0,.18)}'
    + '.in .scrim{opacity:1}.in form{opacity:1;transform:none}'
    + 'header{display:flex;align-items:center;justify-content:space-between}'
    + 'h2{margin:0;font-size:16px;font-weight:500}'
    + 'button{appearance:none;border:0;cursor:pointer;outline:none;border-radius:999px;height:36px;transition:transform .12s ease}'
    + 'button:active{transform:scale(.97)}'
    + '.x{width:36px;margin:-8px;background:none;color:inherit;font-size:20px;line-height:1;padding:0}'
    + '.go{justify-self:end;background:var(--ink);color:var(--bg);padding:0 18px}'
    + '.go[disabled]{opacity:.45;cursor:default}'
    + 'textarea{width:100%;min-height:112px;resize:none;border:1px solid var(--line);border-radius:10px;padding:10px 12px;background:none;color:inherit;font-size:16px;outline:none}'
    + 'textarea:focus{border-color:var(--ink)}textarea::placeholder{color:inherit;opacity:.5}'
    + '.trap{position:absolute;left:-9999px}'
    + 'p{margin:0;min-height:20px}p:empty{display:none}'
    + '.ask{position:fixed;left:50%;bottom:calc(16px + env(safe-area-inset-bottom));display:flex;align-items:center;gap:12px;padding:6px 6px 6px 16px;border-radius:999px;background:var(--ink);color:var(--bg);font-family:var(--font);font-size:14px;white-space:nowrap;opacity:0;transform:translate(-50%,24px);transition:opacity .2s ease,transform .24s cubic-bezier(.2,.8,.2,1);z-index:2147483000}'
    + '.ask.in{opacity:1;transform:translate(-50%,0)}.ask .go{background:var(--bg);color:var(--ink)}.ask .x{margin:0 0 0 -8px}'
    + '@media(max-width:640px){dialog[open]{place-items:end center}form{width:100%;border-radius:14px 14px 0 0;padding-bottom:calc(16px + env(safe-area-inset-bottom));opacity:1;transform:translateY(100%);transition:transform .28s cubic-bezier(.2,.8,.2,1)}}'
    + '@media(prefers-reduced-motion:reduce){*{transition:none!important}}';
  var root, box, form, words, note, go, closing;

  // The box wears the page's own paper, ink and font, light or dark.
  function dress() {
    var paper = '', el = document.body, list = [document.body, document.documentElement];
    for (var i = 0; i < 2 && !paper; i++) {
      var c = getComputedStyle(list[i]).backgroundColor;
      if (c && c !== 'transparent' && !/,\s*0\)$/.test(c)) paper = c;
    }
    var dark = !paper && /dark/.test(getComputedStyle(document.documentElement).colorScheme || '') && matchMedia('(prefers-color-scheme: dark)').matches;
    paper = paper || (dark ? '#111' : '#fff');
    var n = (paper.match(/[\d.]+/g) || []).map(Number);
    if (paper.charAt(0) === 'r' && n.length >= 3) dark = (n[0] * 299 + n[1] * 587 + n[2] * 114) / 1000 < 128;
    var host = root.host.style;
    host.setProperty('--bg', paper);
    host.setProperty('--ink', dark ? '#fff' : '#000');
    host.setProperty('--line', dark ? 'rgba(255,255,255,.22)' : 'rgba(0,0,0,.16)');
    host.setProperty('--font', getComputedStyle(el).fontFamily);
  }

  function build() {
    if (root) return dress();
    var host = document.createElement('div');
    host.setAttribute('data-report-box', '');
    root = host.attachShadow({ mode: 'open' });
    root.innerHTML = '<style>' + CSS + '</style><dialog aria-labelledby="t"><div class="scrim"></div><form novalidate>'
      + '<header><h2 id="t">Report a Problem</h2><button type="button" class="x" aria-label="Close">×</button></header>'
      + '<textarea aria-label="What happened" placeholder="What happened?" maxlength="4000"></textarea>'
      + '<input class="trap" name="website" tabindex="-1" autocomplete="off" aria-hidden="true">'
      + '<p role="status"></p><button class="go" disabled>Send</button></form></dialog>';
    document.body.appendChild(host);
    box = root.querySelector('dialog'); form = root.querySelector('form'); words = root.querySelector('textarea');
    note = root.querySelector('p'); go = form.querySelector('.go');
    root.querySelector('.x').addEventListener('click', close);
    root.querySelector('.scrim').addEventListener('click', close);
    box.addEventListener('cancel', function (e) { e.preventDefault(); close(); });
    // The app's own shortcuts must not fire while somebody is typing here.
    box.addEventListener('keydown', function (e) { if (e.key !== 'Escape') e.stopPropagation(); });
    words.addEventListener('input', function () { go.disabled = words.value.trim().length < 10; note.textContent = ''; });
    form.addEventListener('submit', function (e) { e.preventDefault(); submit(); });
    dress();
  }

  function open(text) {
    build();
    clearTimeout(closing);
    words.hidden = go.hidden = false;
    note.textContent = '';
    if (typeof text === 'string') words.value = text;
    go.disabled = words.value.trim().length < 10;
    go.textContent = 'Send';
    if (!box.open) box.showModal();
    void box.offsetWidth;
    box.classList.add('in');
    words.focus();
  }

  function close() {
    if (!box || !box.open) return;
    box.classList.remove('in');
    closing = setTimeout(function () { box.close(); }, matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 260);
  }

  function done(message) {
    words.value = ''; words.hidden = go.hidden = true;
    note.textContent = message;
    closing = setTimeout(close, 1600);
  }

  function submit() {
    var text = words.value.trim();
    if (go.disabled || text.length < 10) return;
    api.last = text;
    if (!live) return done('Preview. Nothing was sent.');
    go.disabled = true; go.textContent = 'Sending';
    post({ text: text, website: form.elements.website.value }).then(function () { done('Sent. Thank you.'); }, function (e) {
      go.disabled = false; go.textContent = 'Send';
      note.textContent = e && e.message && !/fetch|network|load/i.test(e.message) ? e.message : 'Not sent. Check your connection and try again.';
    });
  }

  function ask(text) {
    if (!document.body) return;
    build();
    var bar = document.createElement('div');
    bar.className = 'ask'; bar.setAttribute('role', 'status');
    bar.innerHTML = '<span>Something broke</span><button type="button" class="go">Report</button><button type="button" class="x" aria-label="Close">×</button>';
    root.appendChild(bar);
    function away() { bar.classList.remove('in'); setTimeout(function () { bar.remove(); }, 260); }
    bar.querySelector('.go').addEventListener('click', function () { away(); open(text); });
    bar.querySelector('.x').addEventListener('click', away);
    void bar.offsetWidth;
    bar.classList.add('in');
  }

  document.addEventListener('click', function (e) {
    var t = e.target && e.target.closest && e.target.closest('[data-report]');
    if (t) { e.preventDefault(); open(); }
  });

  var api = window.HDWReport = { open: open, last: '' };
})();
