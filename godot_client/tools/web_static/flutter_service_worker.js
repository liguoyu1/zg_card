// 老 Flutter Web 客户端的 Service Worker 退场脚本。
//
// 为什么需要它：上一版根路径是 Flutter 应用，它会注册 /flutter_service_worker.js
// 并把 index.html / main.dart.js 缓存进 CacheStorage。新部署把根路径换成了
// Godot 客户端、不再有真实的 SW 文件，浏览器做 SW 更新检查时拿到 404 —— 更新
// 失败，旧 SW 就一直活着，老访客会永远看到缓存的 Flutter 界面。
//
// 这个文件的作用就是「一装就自毁」：接管后清空所有缓存、注销自己，
// 再让已打开的页面重新加载一次，访客就落到新的 Godot 客户端上。
self.addEventListener('install', function () {
  self.skipWaiting();
});

self.addEventListener('activate', function (event) {
  event.waitUntil((async function () {
    try {
      const keys = await caches.keys();
      await Promise.all(keys.map(function (k) { return caches.delete(k); }));
    } catch (e) { /* 清缓存失败不阻塞注销 */ }
    try {
      await self.registration.unregister();
    } catch (e) { /* 同上 */ }
    const clients = await self.clients.matchAll({ type: 'window' });
    clients.forEach(function (c) { c.navigate(c.url); });
  })());
});

self.addEventListener('fetch', function () {
  // 不拦截任何请求，全部走网络
});