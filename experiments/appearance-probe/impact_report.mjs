// Run from experiments/appearance-probe. Only archive what was actually drawn.
// A frame remains on screen until the first captured replacement; no optical flow or generated in-betweens.
import fs from 'node:fs'
import path from 'node:path'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import {execFileSync,spawn} from 'node:child_process'
import {once} from 'node:events'
const bin='.work/blast/encoder/imageio_ffmpeg/binaries/'
const ff=process.env.FFMPEG || (fs.existsSync(bin)?path.resolve(bin+fs.readdirSync(bin).find(s=>s.startsWith('ffmpeg-'))):'ffmpeg')
const root='views/impact/'
const read=f=>JSON.parse(fs.readFileSync(f,'utf8'))
const write=(file,data)=>fs.writeFileSync(root+file,JSON.stringify(data,null,2)+'\n')
const sha=p=>createHash('sha256').update(fs.readFileSync(p)).digest('hex')
const dirs={},runs={},summary={}
const keep=['grain','wood','rush','single','shop','workshop','quick']
const keys=[...keep,'nogpu','gpu','gpu2','nogpu2','nogpu3','gpu3','reinforce']
const names=fs.existsSync('.work/impact/first.log')?[...keys,'first']:keys
const r=(v)=>+v.toFixed(3)
const stats=times=>{
  const list=times.slice(1).map((t,i)=>(t-times[i])*1000).sort((a,b)=>a-b)
  return {fps:r(list.length*1000/list.reduce((a,b)=>a+b)),p95:r(list[Math.ceil(.95*list.length)-1]),
    p99:r(list[Math.ceil(.99*list.length)-1]),max:r(list.at(-1)),over33:list.filter(v=>v>1000/30).length,intervals:list.length}
}
fs.mkdirSync(root,{recursive:true})
for (const name of names){
  const pairs=/^(?:no)?gpu[23]$/.test(name)
  const log=fs.readFileSync('.work/impact/'+(pairs?'pairs':name)+'.log','utf8')
  const loc=dirs[name]=log.match(/^IMPACT (.+)$/m)[1].trim()
  const d=runs[name]=read(loc+(pairs?name:'run')+'.json')
  assert(!Object.keys(d.pending).length && !Object.keys(d.queued).length, name+' stopped with pending work')
  assert.equal(d.calls.length,d.enabled?2:0)
  assert(d.battle.deaths.every(v=>v>0))
  d.device=d.enabled?read(loc+'ready.json'):null
  d.stats=stats(d.timings)
  for(const c of d.calls){
    const i=c.id
    assert.equal(sha(loc+i+'-in.png'),c.input_sha256)
    assert.equal(sha(loc+i+'-out.png'),c.output_sha256)
    if(c.previous)assert.equal(c.refs[1],d.calls.find(p=>p.id===c.previous).output_sha256)
    assert(c.sample>=d.events[c.stage].t)
    if(c.status==='drawn'){
      assert(c.drawn>=c.received && c.received>c.sample)
      assert(c.stage===2||c.drawn<d.events[2].t)
    } else assert(name==='rush'&&i===1&&c.status==='expired'&&!('drawn'in c))
    if(keep.includes(name)||name==='first'){
      for(const what of ['in','out'])fs.copyFileSync(loc+i+'-'+what+'.png',root+name+'-'+i+'-'+what+'.png')
      if(d.film && c.status==='drawn')fs.copyFileSync(loc+'show'+i+'.png',root+name+'-'+i+'.png')
    }
  }
  write(name+'.json',d)
  const {timings,captures,battle,...short}=d
  summary[name]={...short,timingsLast:d.timings.at(-1),battle:{result:battle.result,deaths:battle.deaths}}
  console.log(name,d.stats.fps,d.stats.p99,d.stats.over33,d.calls.map(c=>[r(c.model_ms/1000),c.drawn?r(c.delay_ms/1000):c.status]))
}
for(const name of ['grain','wood','shop','workshop','single','quick','gpu','gpu2','gpu3']){
  assert.deepEqual(runs[name].calls.map(c=>c.input_sha256),runs.grain.calls.map(c=>c.input_sha256))
}
for(const name of keys.filter(x=>x!=='reinforce'))assert.deepEqual(runs[name].battle,runs.nogpu.battle)
assert.equal(runs.single.calls[0].output_sha256,runs.grain.calls[0].output_sha256)
const med=a=>a.sort((a,b)=>a-b)[1]
const metrics={}
for(const group of ['gpu','nogpu']){
  const data=[group,group+'2',group+'3'].map(n=>runs[n])
  const windows=runs.gpu.calls.map(c=>[c.sample,c.drawn])
  metrics[group]=Object.fromEntries(['fps','p95','p99','max','over33'].map(k=>[k,med(data.map(d=>d.stats[k]))]))
  metrics[group].during=med(data.map(d=>{
    let n=0,tm=0
    d.timings.forEach((t,i)=>{
      if(i>0 && windows.some(([a,b])=>d.timings[i-1]>=a&&t<=b)){n++;tm+=t-d.timings[i-1]}
    })
    return r(n/tm)
  }))
}
console.log(metrics)
write('summary.json',{metrics,summary})
fs.writeFileSync(root+'data.js','window.impactData='+JSON.stringify({metrics,summary})+';\n')
if(process.argv.includes('--stats'))process.exit()
const movie=async (name,parts)=>{
  const video=spawn(ff,['-v','error','-y','-f','image2pipe','-vcodec','mjpeg','-framerate','24','-i','-','-an','-vf','scale=in_range=full:out_range=tv,format=yuv420p','-c:v','libx264','-threads','5','-preset','veryfast','-crf','15','-movflags','+faststart',root+name+'.mp4'],{stdio:['pipe','inherit','inherit']})
  const end=once(video,'close')
  for(const part of parts){
    const d=runs[part],frames=d.captures
    let i=0
    for(let k=0;k/24<d.timings.at(-1);k++){
      while(i+1<frames.length && frames[i+1]<=k/24)i++
      if(!video.stdin.write(fs.readFileSync(dirs[part]+'film/'+String(i).padStart(5,'0')+'.jpg'))) await once(video.stdin,'drain')
    }
  }
  video.stdin.end()
  assert.equal((await end)[0],0)
  execFileSync(ff,['-v','error','-xerror','-i',root+name+'.mp4','-f','null','-'])
  console.log('verified',name)
}
await movie('compare',['grain','wood'])
await movie('rush',['rush'])

