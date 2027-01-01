// For Wagle 서비스 워커 — 홈 화면 앱(PWA)용.
// 원칙: 항상 네트워크 먼저(배포하면 바로 새 화면), 안 될 때만 캐시. /api 와 다른 도메인(Supabase, Notion, CDN)은 건드리지 않음.
// 캐시를 비우고 싶으면 VERSION만 올리면 돼요.
const VERSION = 'wagle-v1';
const PRECACHE = [
  '/',
  '/offline.html',
  '/manifest.webmanifest',
  '/assets/app/icon-192.png',
  '/assets/app/icon-512.png',
  '/assets/app/apple-touch-icon.png',
];
// 캐시에 남기지 않을 경로(비밀 페이지 · API)
const SKIP = [/^\/api\//, /^\/backrooms/, /^\/secretboard/];

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(VERSION).then((c) => c.addAll(PRECACHE)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== VERSION).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (SKIP.some((re) => re.test(url.pathname))) return;

  event.respondWith(
    fetch(req)
      .then((res) => {
        if (res.ok && res.type === 'basic') {
          const copy = res.clone();
          caches.open(VERSION).then((c) => c.put(req, copy));
        }
        return res;
      })
      .catch(async () => {
        const cached = await caches.match(req, { ignoreSearch: req.mode === 'navigate' });
        if (cached) return cached;
        if (req.mode === 'navigate') return caches.match('/offline.html');
        return Response.error();
      })
  );
});
