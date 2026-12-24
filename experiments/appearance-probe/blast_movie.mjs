// Encode recorded viewport frames. The comparison layout does not synthesize intervening action.
import fs from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
const bin='.work/blast/encoder/imageio_ffmpeg/binaries/'
const ff=process.env.FFMPEG || (fs.existsSync(bin)?resolve(bin+fs.readdirSync(bin).find(s=>s.startsWith('ffmpeg-'))):'ffmpeg')
const dir='views/blast/'
const call=args=>execFileSync(ff,['-loglevel','error','-y',...args],{stdio:'inherit'})
const codec=['-an','-c:v','libx264','-pix_fmt','yuv420p','-preset','veryfast','-crf','15','-movflags','+faststart']
if(!process.argv.includes('--layout')){
  for(const c of [0,1]){
    let src=[]
    for(let i=0;i<4;i++){
      let fn='.work/blast/cam'+c+'_'+i+'/'
      if(fs.readdirSync(fn).filter(s=>s.endsWith('jpg')).length!==260)throw Error('Incomplete sequence '+fn)
      src.push('-framerate','50','-i',fn+'%03d.jpg')
    }
    call([...src,'-filter_complex','[0:v][1:v][2:v][3:v]xstack=inputs=4:layout=0_0|1280_0|0_820|1280_820,scale=in_range=full:out_range=tv,format=yuv420p','-frames:v','260',...codec,dir+'cam'+c+'.mp4'])
    console.log('encoded',c)
  }
}
const graph=[]
for(let i=0;i<2;i++){
  graph.push('['+i+':v]split=3[x'+i+'0][x'+i+'1][x'+i+'2]')
  for(let j=0;j<3;j++)graph.push('[x'+i+j+']crop=1280:820:'+(j===1?1280:0)+':'+(j===2?820:0)+',scale=624:400:flags=lanczos,setsar=1[p'+i+j+']')
}
graph.push('[p00][p01][p02][p10][p11][p12]xstack=inputs=6:layout=0_0|636_0|1272_0|0_448|636_448|1272_448:fill=0x10191f,pad=1920:1080:12:148:0x10191f[layout]')
function text(str,x,y,pt,col='f3f4ea',extra=''){
  return "drawtext=fontfile='/System/Library/Fonts/STHeiti Light.ttc':text='"+str+"':x="+x+":y="+y+":fontsize="+pt+":fontcolor=0x"+col+(extra?":enable='"+extra+"'":"")
}
let lines=[
 'drawbox=x=14:y=21:w=7:h=47:color=0xe9a863:t=fill',
 text("07 号墙    /    爆炸与动态烟尘",42,24,40),
 text("同一面墙    ·    连续四发    ·    间隔 0.32 秒",695,34,26,"a8c2c6"),
 text("01     白模    /    破口与碎石",24,102,29,"c5d0d5"),
 text("02     纯引擎    /    程序体积",660,102,29,"a6d4c5"),
 text("03     模型辅助    /    本地 4B 素材",1296,102,29,"ffd298"),
 text("正常游戏视角     34 米视宽",28,168,22,"f4d7b3"),
 text("同一时刻     /     拉近至 12 米视宽",24,562,23,'f4d7b3'),
 text("GODOT   /   METAL     ·     M5 PRO",24,1026,21,"9eb9bf"),
 text("发射    ·    飞行中",865,1021,27,'ffc987','lt(n,32)'),
 text("第一发    ·    中部",865,1021,27,'ffc987','between(n,32,47)'),
 text("第二发    ·    左侧",865,1021,27,'ffc987','between(n,48,63)'),
 text("第三发    ·    右侧",865,1021,27,'ffc987','between(n,64,79)'),
 text("第四发    ·    洞沿",865,1021,27,'ffc987','between(n,80,99)'),
 text("烟尘扩散与消散",865,1021,27,'ffc987','between(n,100,217)'),
 text("烟散    ·    核对破口",850,1021,27,'ffc987','gte(n,218)'),
 text("50 帧 / 秒     ·     同步录制",1560,1023,22,'9eb9bf')
]
graph.push('[layout]'+lines.join(',')+',split=3[real][slow][tail]')
graph.push('[real]'+text('原速     1.0 ×',1670,30,31,'ffd298')+',setpts=PTS-STARTPTS[r]')
graph.push('[slow]trim=start_frame=24:end_frame=124,setpts=4*(PTS-STARTPTS),fps=50,'+text('慢放     0.25 ×',1645,30,31,'ffd298')+'[s]')
graph.push('[tail]trim=start_frame=124,setpts=PTS-STARTPTS,'+text('原速     1.0 ×',1670,30,31,'ffd298')+'[t]')
graph.push('[r][s][t]concat=n=3:v=1:a=0,fps=50[video]')
call(['-i',dir+'cam0.mp4','-i',dir+'cam1.mp4','-filter_complex',graph.join(';'),'-map','[video]',...codec,dir+'compare.mp4'])
console.log('encoded compare.mp4')
call(['-ss','0.72','-i',dir+'compare.mp4','-frames:v','1','-q:v','2',dir+'compare.jpg'])
call(['-ss','2.08','-i',dir+'compare.mp4','-frames:v','1','-q:v','2',dir+'smoke.jpg'])
