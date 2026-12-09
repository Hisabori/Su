const button = document.getElementById('retry');
const status = document.getElementById('status');
button.addEventListener('click', async () => {
  button.disabled = true;
  status.textContent = '점검 상태를 확인하고 있어요.';
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 5000);
  try {
    const response = await fetch(new URL('api/maintenance', location.href), {
      cache: 'no-store', credentials: 'omit', signal: controller.signal
    });
    if (!response.ok) throw new Error('unavailable');
    const data = await response.json();
    if (data.active === false) { location.replace(new URL('./', location.href).href); return; }
    status.textContent = '아직 점검 중이에요. 잠시 후 다시 확인해 주세요.';
  } catch (_) { status.textContent = '연결 상태를 확인하고 다시 시도해 주세요.'; }
  finally { clearTimeout(timeout); button.disabled = false; }
});
