// Dedicated shell cache. No Supabase/API calls, credentials, IndexedDB, or
// localStorage are read or removed by this worker.
const RELEASE = '__FINNORA_BUILD__';
const CACHE_PREFIX = 'finnora-shell-';
const CACHE = CACHE_PREFIX + RELEASE;
const scope = new URL(self.registration.scope);
const scoped = (file) => new URL(file, scope).href;
const manifestUrl = scoped('precache_manifest.json');
const allowed = new Set();
const hashed = new Set();

async function manifest(cache) {
  let response = await cache.match(manifestUrl);
  if (!response) {
    response = await fetch(manifestUrl, {cache:'no-store'});
    if (!response.ok) throw Error('Manifest unavailable');
    await cache.put(manifestUrl, response.clone());
  }
  const data = await response.json();
  for (const e of data.entries) {
    if (e.url === 'version.json' || e.url === 'finnora-sw.js' || e.url === 'flutter_service_worker.js') continue;
    // JS release uses CanvasKit; do not prefetch unused Wasm renderer binaries.
    if (/^canvaskit\/(skwasm|wimp)/.test(e.url) || /^assets\/NOTICES\./.test(e.url)) continue;
    const url = scoped(e.url);
    allowed.add(url);
    if (e.urlHashed) hashed.add(url);
  }
}

self.addEventListener('install', event => event.waitUntil((async()=>{
  const cache = await caches.open(CACHE);
  try {
    await manifest(cache);
    // Only the generated build's public static files are precached.
    await Promise.all([...allowed].map(async url=>{
      const response = await fetch(url,{cache:'reload'});
      if (!response.ok) throw Error('Missing shell file');
      await cache.put(url,response);
    }));
  } catch (e) {
    await caches.delete(CACHE);
    throw e;
  }
})()));
self.addEventListener('activate', event => event.waitUntil((async()=>{
  const cache=await caches.open(CACHE);
  await manifest(cache);
  // Activation naturally waits for older clients to close unless the user
  // explicitly requests an update; do not erase browser data of any kind.
  for (const key of await caches.keys()) if (key.startsWith(CACHE_PREFIX)&&key!==CACHE) await caches.delete(key);
  await self.clients.claim();
})()));
self.addEventListener('message', event=>{
  if (event.data?.type==='FINNORA_ACTIVATE') self.skipWaiting();
});
self.addEventListener('fetch', event=>{
  const r=event.request, u=new URL(r.url);
  if(r.method!=='GET'||u.origin!==scope.origin||!u.pathname.startsWith(scope.pathname))return;
  const isNavigation=r.mode==='navigate'&&(u.pathname===scope.pathname||u.pathname===scope.pathname+'index.html');
  const clean=new URL(u.href);clean.search='';clean.hash='';
  // version check MUST be a real network request; never return a stale answer.
  if(clean.href===scoped('version.json')||clean.href===manifestUrl||clean.href===scoped('finnora-sw.js'))return;
  event.respondWith((async()=>{
    const cache=await caches.open(CACHE);
    if(!allowed.size) await manifest(cache).catch(()=>{});
    if(isNavigation){
      try {
        const online=await fetch(r,{cache:'no-store'});
        if(online.ok)return online;
      }catch(_){}
      return await cache.match(scoped('index.html'))||Response.error();
    }
    // Unrecognized files are never cached. In particular, no application data.
    if(!allowed.has(clean.href))return fetch(r);
    if(hashed.has(clean.href)){
      const old=await cache.match(clean.href);
      if(old)return old;
    }
    // Revalidate unversioned scripts/fonts; offline use the installed shell.
    try{
      const online=await fetch(r,{cache:'no-store'});
      if(online.ok)return online;
    }catch(_){}
    return await cache.match(clean.href)||Response.error();
  })());
});
