// node encode.cjs <作業用コピー> <出力.mp4>（macOS、FFmpeg の drawtext を使用）
const fs = require('node:fs')
const path = require('node:path')
const {spawn} = require('node:child_process')
const {once} = require('node:events')
const styles = [
    ['main','フォトリアル風'],['cinematic','シネマ風'],['stylized','イラスト風'],
    ['toon','トゥーン風'],['pixel','ドット絵風'],['lowpoly','ローポリ風'],
    ['fantasy','ファンタジー風'],['lava','溶岩風'],['mist','川霧風']
]
const dir = path.join(process.argv[2],'build/shots')
const jp = '/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc'
const mono = '/System/Library/Fonts/SFNSMono.ttf'
let filters = [], files = [], chapters = []
for (const [i,[name,label]] of styles.entries()) {
    const count = i===0 ? 216 : 96
    const start = files.length
    chapters.push([start/24,label])
    const caption = (title,beg,end) => {
        const width = 168 + title.length*40
        const x = 720-width/2
        const inRange = ":enable='between(n,"+beg+","+end+")'"
        filters.push("drawbox=x="+x+":y=756:w="+width+":h=82:color=0x061520@0.79:t=fill"+inRange,
          "drawbox=x="+(x+119)+":y=781:w=2:h=32:color=0x99eee2@0.85:t=fill"+inRange,
          "drawtext=fontfile='"+mono+"':text='0"+(i+1)+" / 9':fontsize=22:fontcolor=0xa5ede4:x="+(x+20)+":y=797-text_h/2"+inRange,
          "drawtext=fontfile='"+jp+"':text='"+title+"':fontsize=40:fontcolor=white:x="+(x+144)+":y=797-text_h/2"+inRange)
    }
    if (i===0) {
        caption(label,0,95)
        caption(label+'・水中へ',96,215)
    } else caption(label,start,start+count-1)
    for(let j=0;j<count;j++) files.push(path.join(dir,name+'-'+j+'.png'))
}
console.log(chapters)
async function encode(){
    const preview = process.env.PREVIEW
    const command = spawn('ffmpeg',['-v','error','-y','-f','image2pipe','-framerate','24','-c:v','png','-i','-','-vf',filters.join(','),
        ...(preview ? ['-frames:v','1'] : ['-c:v','libx264','-pix_fmt','yuv420p','-crf','16','-preset','fast','-movflags','+faststart']),process.argv[3]],{stdio:['pipe','inherit','inherit']})
    const done = once(command,'close')
    for (const file of preview ? files.slice(0,1) : files) {
        if(!command.stdin.write(fs.readFileSync(file))) await once(command.stdin,'drain')
    }
    command.stdin.end()
    if((await done)[0]) throw Error('FFmpeg failed')
}
encode().catch(err=>{console.error(err);process.exitCode=1})
