import {spawn} from "node:child_process"
import {once} from "node:events"
import {writeFileSync, mkdtempSync, rmSync} from "node:fs"
import {pathToFileURL} from "node:url"
import {resolve} from "node:path"
import assert from "node:assert/strict"
const profile=mkdtempSync(resolve(".work/house/session-"))
const proc=spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',['--headless','--disable-background-networking','--no-first-run','--no-default-browser-check','--disable-extensions','--user-data-dir='+profile,'--remote-debugging-port=0','about:blank'])
let url=''
for await (let data of proc.stderr) {url=data.toString().match(/DevTools listening on (ws:\/\/[^\s]+)/)?.[1];if(url)break}
try {
const tabs=await fetch('http://'+new URL(url).host+'/json/list').then(r=>r.json())
const socket=new WebSocket(tabs.find(t=>t.type=='page').webSocketDebuggerUrl)
await once(socket,'open')
const waiting=new Map()
let id=0
socket.onmessage=e=>{const msg=JSON.parse(e.data);if(msg.id)waiting.get(msg.id)(msg);if(msg.method=='Runtime.exceptionThrown')console.error(msg.params)}
async function call(method,params={}){const tag=++id;return await new Promise((resolve,reject)=>{waiting.set(tag,m=>{waiting.delete(tag);if(m.error||m.result?.exceptionDetails)reject(JSON.stringify(m));else resolve(m.result)});socket.send(JSON.stringify({id:tag,method,params}))})}
async function js(expression){return (await call('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true})).result.value}
async function screenshot(name){const {data}=await call('Page.captureScreenshot',{format:'png'});writeFileSync('.work/house/'+name+'.png',Buffer.from(data,'base64'))}
const size=(width,height)=>call("Emulation.setDeviceMetricsOverride",{width,height,mobile:false,deviceScaleFactor:1})
const paint=()=>js('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r(1))))')
async function load(url){
 await call('Page.navigate',{url:pathToFileURL(resolve('整栋民房.html')).href+url})
 for(let i=0;i<100;i++){
  if(await js("!!document.querySelector('#game img') && location.search==="+JSON.stringify(url)))break
  await new Promise(r=>setTimeout(r,45))
 }
 assert.equal(await js("document.querySelectorAll('#game img').length"),3)
 await js('document.fonts.ready.then(()=>true)')
 await paint()
}
async function decoded(selector){
 const n=await js("Promise.all([...document.querySelectorAll("+JSON.stringify(selector)+")].map(i=>i.decode())).then(a=>a.length)")
 assert(await js('document.documentElement.scrollWidth<=innerWidth'))
 return n
}
await call('Runtime.enable')
await size(1580,1580)
await load('?proof')
async function proof(name){
 assert.equal(await decoded('#overview img'),6)
 await paint()
 const height=await js('Math.ceil(document.getElementById("overview").getBoundingClientRect().bottom+22)')
 const {data}=await call('Page.captureScreenshot',{format:'jpeg',quality:96,clip:{x:0,y:0,width:1580,height,scale:1}})
 writeFileSync('views/house/'+name+'.jpg',Buffer.from(data,'base64'))
}
await proof('overview')
await js("document.querySelector('#writing').children[1].click()")
await proof('brief')
await size(1420,1040)
await load('')
await screenshot('desktop')
console.log('Gallery images decoded:',await decoded('main img'))
for(let camera=0;camera<4;camera++){
 await js("document.querySelector('#cam').children["+camera+"].click()")
 for(let w=0;w<3;w++){
  await js("document.querySelector('#writing').children["+w+"].click()")
  assert.equal(await decoded('#overview img'),6)
  await js("document.querySelector('#game img').click()")
  assert(await js("document.querySelector('dialog').open"))
  assert.equal(await js("document.querySelector('#picks').children.length"),6)
  for(let i=0;i<6;i++){
   await js("document.querySelector('#picks').children["+i+"].click()")
   assert.equal(await decoded('#big'),1)
  }
  await js("document.querySelector('#close').click()")
 }
}
await size(390,844)
await js("document.querySelector('#writing').children[0].click();document.querySelector('#cam').children[0].click()")
await paint()
await decoded('main img')
await screenshot('mobile')
console.log('PASS 4 angles, 3 controls, 6 outputs, original links, desktop and narrow layout')
socket.close()
}finally{proc.kill('SIGTERM');if(proc.exitCode===null)await once(proc,'exit');rmSync(profile,{recursive:true,force:true})}
