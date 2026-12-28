// Runs in every frame, in its own world, and reports addresses that look like videos.
// It only reads the page; it changes nothing on it.
(() => {
  if (window.__mkvcastProbe) return;
  window.__mkvcastProbe = true;

  const VIDEO = /\.(mkv|mk3d|webm|mp4|m4v|mov|avi|wmv|flv|m2ts|m3u8|mpd)(?=$|[?#&"'\/])/i;
  const seen = new Set();

  const report = (address, source, title) => {
    if (!address) return;
    let url;
    try { url = new URL(address, document.baseURI); } catch { return; }
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return;
    const key = url.href;
    if (seen.has(key) || seen.size > 500) return;
    seen.add(key);
    window.webkit.messageHandlers.mkvcast.postMessage({
      url: key, source, title: (title || '').trim().slice(0, 200)
    });
  };

  const scan = () => {
    for (const el of document.querySelectorAll('video, video source')) {
      report(el.currentSrc || el.src || el.getAttribute('src'), 'player', '');
    }
    for (const a of document.querySelectorAll('a[href]')) {
      let path = '';
      try { path = decodeURIComponent(a.pathname || ''); } catch { path = a.pathname || ''; }
      if (VIDEO.test(path) && /\.\w+$/.test(path)) report(a.href, 'link', a.textContent);
    }
  };

  const onRequest = (entries) => {
    for (const entry of entries) {
      let name = entry.name;
      try { name = decodeURIComponent(name); } catch {}
      if (VIDEO.test(name)) report(entry.name, 'network', '');
    }
  };
  try {
    new PerformanceObserver((list) => onRequest(list.getEntries()))
      .observe({ type: 'resource', buffered: true });
  } catch {}

  let timer = 0;
  const later = () => { if (!timer) timer = setTimeout(() => { timer = 0; scan(); }, 400); };
  const start = () => {
    scan();
    new MutationObserver(later).observe(document.documentElement,
      { childList: true, subtree: true, attributes: true, attributeFilter: ['src', 'href'] });
    for (const event of ['loadstart', 'loadedmetadata', 'error', 'play']) {
      document.addEventListener(event, later, true);
    }
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})();
