// ギャラリーと同じシーンを毎フレーム GPU で描き出す。引数は作業用コピーのパス。
const fs = require('node:fs')
const path = require('node:path')
const file = 'src/dev/render/SceneRender.flix'
let src = fs.readFileSync(path.join(__dirname,file),'utf8')
src = src.replace("def movie(): Bool = false","def movie(): Bool = true")
fs.writeFileSync(path.join(process.argv[2],file),src)
