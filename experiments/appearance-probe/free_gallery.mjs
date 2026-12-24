import {spawn} from "node:child_process"
import {once} from "node:events"
import {writeFileSync, mkdtempSync, rmSync} from "node:fs"
import {pathToFileURL} from "node:url"
import {resolve} from "node:path"
import assert from "node:assert/strict"
const profile=mkdtempSync(resolve(".work/free/session-"))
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
async function screenshot(name){const {data}=await call('Page.captureScreenshot',{format:'png'});writeFileSync('.work/free/'+name+'.png',Buffer.from(data,'base64'))}
const size=(width,height)=>call("Emulation.setDeviceMetricsOverride",{width,height,mobile:false,deviceScaleFactor:1})
const paint=()=>js('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r(1))))')
async function load(params){
 await call("Page.navigate",{url:pathToFileURL(resolve('自由布置.html')).href+params})
 for(let n=0;n<120;n++){
  if(await js("!!document.querySelector('#grid img')&&location.search==="+JSON.stringify(params)))break
  await new Promise(ok=>setTimeout(ok,50))
 }
 await js('document.fonts.ready.then(()=>true)')
 await paint()
}
async function check(selector,n){
 const count=await js('Promise.all([...document.querySelectorAll('+JSON.stringify(selector)+')].map(i=>i.decode())).then(a=>a.length)')
 assert.equal(count,n)
 assert(await js("document.documentElement.scrollWidth<=innerWidth"))
}
const click=(id,n)=>js('document.getElementById("'+id+'").children['+n+'].click()')
await call('Runtime.enable')
await size(1800,1720)
await load('?sheet')
for(const [i,name] of [[0,'overview'],[1,'near'],[4,'back']]){
 await click('cameras',i)
 await check('#grid img',12)
 await paint()
 const height=await js('Math.ceil(document.getElementById("board").getBoundingClientRect().bottom+19)')
 const {data}=await call('Page.captureScreenshot',{format:'jpeg',quality:95,clip:{x:0,y:0,width:1800,height,scale:1}})
 writeFileSync('views/free/'+name+'.jpg',Buffer.from(data,'base64'))
}
await size(1420,1024)
await load('')
await check('main img',14)
await screenshot('desktop')
for(let c=0;c<5;c++){
 await click('cameras',c)
 for(let n=2;n<=7;n++){
  await js("chosen="+n+";grid()")
  await check('#grid img',12)
 }
 await click('layouts',0)
 await js("document.querySelector('#grid .row button').click()")
 assert(await js("document.querySelector('#zoom').open"))
 for(let j=0;j<5;j++){
  await click('lens',j)
  await check('dialog img',2)
 }
 await js("$('wipe').value=31;$('wipe').oninput()")
 assert.equal(await js("$('divider').style.left"),'31%')
 await js('$("exit").click()')
}
for(let i=0;i<3;i++){
 await click('profiles',i)
 for(let n=0;n<10;n++){
   await click('steps',n)
   await check('#feed',1)
 }
 await click('orders',i)
 assert.equal(await js('document.querySelectorAll("#battle tbody tr").length'),3)
}
await size(390,844)
await click('cameras',0)
await click('layouts',0)
await check('main img',14)
await screenshot('mobile')
console.log('PASS 12 panels x 5 angles x 6 rounds, zoom, 30 steps, combat and mobile layouts')
socket.close()
}finally{proc.kill('SIGTERM');if(proc.exitCode===null)await once(proc,'exit');rmSync(profile,{recursive:true,force:true})}
