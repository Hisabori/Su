// Required shell updates; server results and user storage are never cleared.
if ('serviceWorker' in navigator && window.isSecureContext) {
  let refreshing = false;
  function unlockView() {
    document.querySelector('flutter-view')?.removeAttribute('inert');
  }
  async function prepareRefresh() {
    let banner = document.getElementById('pwa-update');
    if (!banner) {
      banner = document.createElement('aside');
      banner.id = 'pwa-update';
      banner.setAttribute('role', 'alert');
      document.body.append(banner);
    }
    banner.textContent = '필수 업데이트를 준비하고 있어요. 진행 중인 작업을 저장합니다.';
    document.querySelector('flutter-view')?.setAttribute('inert', '');
    if (typeof window.suhoBeforeUpdate === 'function') await window.suhoBeforeUpdate();
    banner.textContent = '최신 버전으로 새로고침합니다.';
  }
  navigator.serviceWorker.addEventListener('message', async event => {
    if (event.data?.type !== 'PREPARE_REFRESH' || refreshing) return;
    refreshing = true;
    try {
      await prepareRefresh();
      event.ports[0]?.postMessage({ready:true});
    } catch (_) {
      unlockView();
      event.ports[0]?.postMessage({ready:false});
      const banner = document.getElementById('pwa-update');
      banner.textContent = '작업 임시저장을 확인하지 못했습니다. 저장 공간을 확인하고 다시 시도해 주세요.';
      const retry = document.createElement('button');
      retry.type = 'button';
      retry.textContent = '저장 후 새로고침';
      retry.onclick = async () => {
        retry.disabled = true;
        try {
          await prepareRefresh();
          window.location.reload();
        } catch (_) {
          unlockView();
          banner.textContent = '임시저장을 확인하지 못했습니다. 저장 공간을 확인해 주세요.';
          retry.disabled = false;
          banner.append(retry);
        }
      };
      banner.append(retry);
      refreshing = false;
    }
  });
  window.addEventListener('load', async () => {
    try {
      const registration = await navigator.serviceWorker.register('service-worker.js', {updateViaCache:'none'});
      // Migrate a worker installed by an older app as well.
      registration.waiting?.postMessage({type:'ACTIVATE_UPDATE'});
      await registration.update();
      window.setInterval(() => { if (!document.hidden) registration.update().catch(() => {}); }, 60000);
      document.addEventListener('visibilitychange', () => { if (!document.hidden) registration.update().catch(() => {}); });
    } catch (_) { /* An offline launch retains the last complete shell. */ }
  });
}
window.suhoResetShell = async () => {
  // Clear ONLY static app-shell caches & stale service workers; never touch localStorage/IndexedDB work records.
  try {
    if ('serviceWorker' in navigator) {
      const regs = await navigator.serviceWorker.getRegistrations();
      await Promise.all(regs.map(r => r.unregister().catch(() => {})));
    }
    if ('caches' in window) {
      const keys = await caches.keys();
      await Promise.all(
        keys
          .filter(k => k.startsWith('suho-shell-') || k.startsWith('flutter-app-'))
          .map(k => caches.delete(k).catch(() => {}))
      );
    }
  } catch (_) {}
  location.reload();
};
window.setTimeout(() => {
  if (!document.getElementById('loading')) return;
  const text = document.getElementById('loading-text');
  if (text) text.textContent = '연결이 느립니다. 잠시 기다리거나 다시 불러와 주세요.';
  for (const id of ['reload', 'reset-shell']) {
    const button = document.getElementById(id);
    if (button) button.style.display = 'inline-block';
  }
}, 20000);
