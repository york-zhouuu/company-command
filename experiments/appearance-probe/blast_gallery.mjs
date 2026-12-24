import {spawn} from "node:child_process"
import {once} from "node:events"
import {writeFileSync, mkdtempSync, rmSync} from "node:fs"
import {pathToFileURL} from "node:url"
import {resolve} from "node:path"
import assert from "node:assert/strict"
const profile=mkdtempSync(resolve(".work/blast/session-"))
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
async function screenshot(name){const {data}=await call('Page.captureScreenshot',{format:'png'});writeFileSync('.work/blast/'+name+'.png',Buffer.from(data,'base64'))}
const size=(width,height)=>call("Emulation.setDeviceMetricsOverride",{width,height,mobile:false,deviceScaleFactor:1})
const paint=()=>js('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r(1))))')
async function until(expression) {
 for(let n=0;n<150;n++){
   if(await js(expression))return
   await new Promise(ok=>setTimeout(ok,40))
 }
 throw Error("Timeout "+expression)
}
await call('Runtime.enable')
await size(1512,1000)
await call("Page.navigate",{url:pathToFileURL(resolve('爆炸烟尘.html')).href})
await until("!!document.querySelector('canvas') && !pending && v.readyState>1")
await js('document.fonts.ready.then(()=>true)')
await paint()
await screenshot('desktop')
for(let c=0;c<2;c++){
 await js("$('views').children["+c+"].click()")
 await until('!pending && !v.seeking && v.readyState>=2')
 for(let m=0;m<3;m++){
  await js("$('modes').children["+m+"].click()")
  assert.equal(await js("document.querySelectorAll('canvas').length"),[3,2,4][m])
  await js("document.querySelector('canvas').click()")
  assert.equal(await js("document.querySelectorAll('canvas').length"),1)
  await js("document.querySelector('canvas').click()")
 }
 await js("$('modes').children[0].click()")
 for(let i of [0,1,2,3,4,5,6,7,8]){
  await js("$('keys').children["+i+"].click()")
  await until('!v.seeking && v.readyState>=2 && frame===keys['+i+']')
  if(i==5 && c===1)await screenshot('near')
 }
}
await js("$('seek').value=52;$('seek').dispatchEvent(new Event('input'))")
await until("!v.seeking && frame===52")
await js("$('rate').value='.25';$('rate').onchange();$('restart').click()")
await until("v.playbackRate===.25 && !v.paused && frame>1 && frame<45")
await js("$('play').click()")
assert(await js('v.paused'))
await size(390,840)
await paint()
assert(await js("document.documentElement.scrollWidth<=innerWidth"))
await screenshot('mobile')
console.log('PASS 2 cameras, 3 modes, 9 time markers, enlarged views, timeline, speed, play, mobile')
socket.close()
}finally{proc.kill('SIGTERM');if(proc.exitCode===null)await once(proc,'exit');rmSync(profile,{recursive:true,force:true})}
