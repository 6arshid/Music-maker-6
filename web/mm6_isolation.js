// Edner records 6: makes the page "cross-origin isolated".
//
// The engine runs on several threads that share memory (SharedArrayBuffer),
// and browsers allow that only on an isolated page. The server should send
// these two headers with every file (see web_hosting/ in the release):
//
//   Cross-Origin-Opener-Policy: same-origin
//   Cross-Origin-Embedder-Policy: require-corp
//
// When it does not, this file installs itself as a service worker that adds
// them to every response, and reloads the page once. It needs HTTPS (or
// localhost), like every service worker.

if (typeof window === 'undefined') {
  self.addEventListener('install', () => self.skipWaiting());
  self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));
  self.addEventListener('fetch', (event) => {
    const request = event.request;
    if (request.cache === 'only-if-cached' && request.mode !== 'same-origin') return;
    event.respondWith(
      fetch(request).then((response) => {
        if (response.status === 0) return response;
        const headers = new Headers(response.headers);
        headers.set('Cross-Origin-Embedder-Policy', 'require-corp');
        headers.set('Cross-Origin-Opener-Policy', 'same-origin');
        headers.set('Cross-Origin-Resource-Policy', 'cross-origin');
        return new Response(response.body, {
          status: response.status,
          statusText: response.statusText,
          headers,
        });
      }),
    );
  });
} else {
  window.mm6Isolation = (() => {
    if (window.crossOriginIsolated) return 'isolated';
    if (!window.isSecureContext || !('serviceWorker' in navigator)) return 'impossible';
    // Reload at most once per tab: if the headers still do not arrive, the
    // page says so instead of reloading for ever.
    const key = 'mm6-isolation-reloaded';
    if (sessionStorage.getItem(key)) return 'failed';
    navigator.serviceWorker.register(document.currentScript.src).then(
      (registration) => {
        const reload = () => {
          sessionStorage.setItem(key, '1');
          location.reload();
        };
        if (registration.active && !navigator.serviceWorker.controller) {
          reload();
        } else {
          navigator.serviceWorker.addEventListener('controllerchange', reload);
        }
      },
      (error) => {
        console.error('Edner records 6: service worker:', error);
        window.dispatchEvent(new Event('mm6-isolation-failed'));
      },
    );
    return 'installing';
  })();
  if (window.crossOriginIsolated) sessionStorage.removeItem('mm6-isolation-reloaded');
}
