const CACHE = "reel-pace-shell-v2";
const SHELL = [
  "./", "./index.html", "./style.css", "./app.mjs", "./stats.mjs", "./instagram.mjs",
  "./jszip.min.js", "./manifest.webmanifest", "./icon-180.png", "./icon-192.png", "./icon-512.png",
];

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(SHELL)));
});

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.filter((key) => key.startsWith("reel-pace-shell-") && key !== CACHE).map((key) => caches.delete(key)));
    await self.clients.claim();
  })());
});

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET" || !request.url.startsWith(self.registration.scope)) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    if (request.mode === "navigate") {
      try {
        return await fetch(request);
      } catch {
        return (await cache.match("./index.html")) ?? Response.error();
      }
    }
    return (await cache.match(request)) ?? fetch(request);
  })());
});
