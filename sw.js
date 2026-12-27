// Network first, so updates show straight away; the saved copy is used offline.
const CACHE="shred-v3",FILES=["./","index.html","manifest.webmanifest","icon.png","icon-boy.png","manifest-boy.webmanifest"];
self.addEventListener("install",e=>{e.waitUntil(caches.open(CACHE).then(c=>c.addAll(FILES)));self.skipWaiting()});
self.addEventListener("activate",e=>e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k.startsWith("shred-")&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener("fetch",e=>{
  if(e.request.method!=="GET"||new URL(e.request.url).origin!==location.origin)return;
  e.respondWith(fetch(e.request).then(r=>{if(r.ok){const copy=r.clone();caches.open(CACHE).then(c=>c.put(e.request,copy))}return r}).catch(()=>caches.match(e.request,{ignoreSearch:true})));
});
// water reminders sent by the server
self.addEventListener("push",e=>{let d={};try{d=e.data?e.data.json():{}}catch(x){d={body:e.data&&e.data.text()}}
  e.waitUntil(self.registration.showNotification(d.title||"Sip time 💧",{body:d.body||"Time for a glass of water",icon:"icon.png",badge:"icon.png",tag:"water",renotify:true,data:{url:d.url||"./"}}))});
self.addEventListener("notificationclick",e=>{e.notification.close();
  e.waitUntil(clients.matchAll({type:"window",includeUncontrolled:true}).then(ws=>{for(const w of ws)if("focus" in w)return w.focus();return clients.openWindow((e.notification.data&&e.notification.data.url)||"./")}))});
