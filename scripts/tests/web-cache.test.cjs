const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

function runtime() {
  const listeners = {}; const storage=new Map();
  const origin='https://finnora.example/';
  let online=true;
  let skipped=false;
  const appFiles=[
    {url:'index.html',urlHashed:false},
    {url:'flutter_bootstrap.js',urlHashed:false},
    {url:'main.dart.abcd.js',urlHashed:true},
    {url:'version.json',urlHashed:false},
    {url:'canvaskit/skwasm.wasm',urlHashed:false},
  ];
  const caches={
    async open(name){if(!storage.has(name))storage.set(name,new Map());const m=storage.get(name);return{
      async match(url){return m.get(url)?.clone()},
      async put(url,response){m.set(url,response.clone())}
    }},
    async keys(){return [...storage.keys()]},
    async delete(name){return storage.delete(name)}
  };
  const fetch=async(input)=>{
    if(!online)throw Error('offline');
    const url=typeof input==='string'?input:input.url;
    if(url.endsWith('precache_manifest.json'))return new Response(JSON.stringify({entries:appFiles}));
    return new Response('network:'+url);
  };
  const self={registration:{scope:origin},clients:{claim:async()=>{}},
    addEventListener:(key,fn)=>listeners[key]=fn,skipWaiting:()=>{skipped=true;}};
  const src=fs.readFileSync('web/finnora-sw.js','utf8').replace('__FINNORA_BUILD__','test');
  vm.runInNewContext(src,{URL,Response,fetch,caches,self,Set,Promise,Error});
  async function lifetime(type){let p;listeners[type]({waitUntil:x=>p=x});await p;}
  function request(url,mode='cors',method='GET'){let result;listeners.fetch({request:{url,method,mode},respondWith:p=>result=p});return result;}
  return {storage,caches,request,lifetime,offline:()=>online=false,online:()=>online=true,skip:()=>listeners.message({data:{type:'FINNORA_ACTIVATE'}}),skipped:()=>skipped};
}
test('precache only generated shell assets, cold offline navigation and hashed JS work, release checks are network-only',async()=>{
  const r=runtime();
  await r.lifetime('install');
  const cache=r.storage.get('finnora-shell-test');
  assert(cache.has('https://finnora.example/main.dart.abcd.js'));
  assert(!cache.has('https://finnora.example/version.json'));
  assert(!cache.has('https://finnora.example/canvaskit/skwasm.wasm'));
  await r.lifetime('activate');
  r.offline();
  assert.equal(await (await r.request('https://finnora.example/','navigate')).text(),'network:https://finnora.example/index.html');
  assert.equal(await (await r.request('https://finnora.example/main.dart.abcd.js')).text(),'network:https://finnora.example/main.dart.abcd.js');
  assert.equal(r.request('https://finnora.example/version.json'),undefined);
  assert.equal(r.request('https://db.supabase.co/rest/v1/transactions'),undefined);
  assert.equal(r.request('https://finnora.example/','cors','POST'),undefined);
});
test('activation removes previous shell caches only; never forces reload',async()=>{
  const r=runtime();
  await r.caches.open('finnora-shell-old');await r.caches.open('unrelated');
  await r.lifetime('install');
  assert.equal(r.skipped(),false);
  await r.lifetime('activate');
  assert(!r.storage.has('finnora-shell-old'));
  assert(r.storage.has('unrelated'));assert(r.storage.has('finnora-shell-test'));
  r.skip();assert(r.skipped());
});
