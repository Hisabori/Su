{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({
  onEntrypointLoaded: async function(engineInitializer) {
    try {
      const appRunner = await engineInitializer.initializeEngine();
      await appRunner.runApp();
      if (window.__suhoBoot) {
        window.__suhoBoot.status = 'ready';
        window.__suhoBoot.readyAt = Date.now();
      }
      document.getElementById('loading')?.remove();
    } catch (_) {
      if (window.__suhoBoot) window.__suhoBoot.status = 'engine_error';
      const text = document.getElementById('loading-text');
      if (text) text.textContent = '앱을 열지 못했습니다. 다시 불러오거나 앱 캐시 복구를 시도해 주세요.';
      for (const id of ['reload', 'reset-shell']) {
        const button = document.getElementById(id);
        if (button) button.style.display = 'inline-block';
      }
    }
  }
});
