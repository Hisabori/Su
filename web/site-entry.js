// Check only at entry: never interrupt a running shift or clear saved drafts.
(async () => {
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
  } finally { clearTimeout(timeout); }
  if (active) {
    location.replace(new URL('maintenance.html', document.baseURI).href);
    return;
  }
  const script = document.createElement('script');
  script.src = new URL('flutter_bootstrap.js', document.baseURI).href;
  script.async = true;
  document.body.appendChild(script);
})();
