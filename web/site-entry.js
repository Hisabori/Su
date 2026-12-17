// Check only at entry: never interrupt a running shift or clear saved drafts.
(async () => {
  const startedAt = Date.now();
  window.__suhoBoot = { startedAt, status: 'checking_maintenance' };
  function showBootRecovery(message) {
    const text = document.getElementById('loading-text');
    if (text) text.textContent = message;
    for (const id of ['reload', 'reset-shell']) {
      const el = document.getElementById(id);
      if (el) el.style.display = 'inline-block';
    }
  }
  let active = false;
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 2500);
  try {
    const response = await fetch(new URL('api/maintenance', document.baseURI), {
      cache: 'no-store', credentials: 'omit', signal: controller.signal
    });
    if (response.ok) active = (await response.json()).active === true;
  } catch (_) {
    // Preserve offline app-shell access when availability cannot be checked.
  } finally {
    clearTimeout(timeout);
    window.__suhoBoot.maintenanceCheckMs = Date.now() - startedAt;
  }
  if (active) {
    window.__suhoBoot.status = 'maintenance';
    location.replace(new URL('maintenance.html', document.baseURI).href);
    return;
  }
  window.__suhoBoot.status = 'loading_bootstrap';
  const script = document.createElement('script');
  script.src = new URL('flutter_bootstrap.js', document.baseURI).href;
  script.async = true;
  script.onerror = () => {
    window.__suhoBoot.status = 'bootstrap_script_error';
    showBootRecovery('앱 실행 파일을 불러오지 못했습니다. 네트워크를 확인하거나 앱 캐시를 복구해 주세요.');
  };
  document.body.appendChild(script);
})();
