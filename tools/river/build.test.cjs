'use strict'

const {test} = require('node:test')
const assert = require('node:assert/strict')
const {inflateSync} = require('node:zlib')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {build, layout, shaders} = require('./build.cjs')
const channel = require('./channel.cjs')

// Read the baker's RGB8 PNGs (one IDAT, no scanline filters).
function dimensions(png) {
  return [png.readUInt32BE(16), png.readUInt32BE(20)]
}
function pixels(options) {
  const config = layout({origin:[0,0], size:[2,4], density:8})
  const png = channel(config, options)
  const data = inflateSync(png.subarray(41, 41 + png.readUInt32BE(33)))
  const [width] = dimensions(png)
  return (tile, i, j) => {
    const start = 1 + j*(width*3 + 1) + (tile*16 + i)*3
    return [...data.subarray(start, start + 3)]
  }
}

test('flat water includes four tiles, two shaders and a matching manifest', t => {
  const out = fs.mkdtempSync(path.join(os.tmpdir(), 'river-'))
  t.after(() => fs.rmSync(out, {recursive:true}))
  build(out)
  const read = name => fs.readFileSync(path.join(out,name))
  const manifest = JSON.parse(read('manifest.json'))
  const fields = String(read('step.wgsl')) + String(read('resolve.wgsl'))
  assert.deepEqual([
    manifest.cells, dimensions(read('channel.png')), dimensions(read('capillaries.png')),
    manifest.wakeSlots, fields.includes('{{'), fields.includes('inputs.extra[i]')
  ], [[256,384], [1024,384], [512,512], 15, false, true])
})

test('a 1/16384 m step survives both height bytes and uniform shade is retained', () => {
  const get = pixels({elevation: x => x < 1 ? -1/16384 : 0, shade: () => 1})
  assert.deepEqual([get(2,7,10).slice(1), get(2,8,10).slice(1), get(1,8,10)[0]],
    [[127,255], [128,0], 0])
})

test('obstacles generate wakes only downstream', () => {
  const get = pixels({obstacles:[{x:1,z:2,radius:.5}]})
  assert.deepEqual([get(0,8,16)[0], get(0,8,8)[2], get(0,8,24)[2] > 0], [255,0,true])
})

test('the seed excludes isolated water behind a dry ridge', () => {
  const get = pixels({bed: x => Math.abs(x-1) < .25 ? .2 : -1.5, seed:[.5,.5]})
  assert.deepEqual([get(0,1,8)[0],get(0,15,8)[0]], [0,255])
})

test('a custom force replaces dynamic inputs and the sun can be vertically above the grid', () => {
  const motion = {force:'vec3f(1.,0.,0.)'}
  const config = layout({size:[4,8], density:64, sun:[0,0], motion})
  const {step,resolve} = shaders(config,motion)
  assert.deepEqual([config.wakeSlots, config.hz, step.includes('extra:'), step.includes(motion.force),
    resolve.includes('vec2i(512,0)'), resolve.includes('lift=')], [0,150,false,true,true,false])
})

test('compact dispatch only adds the atlas hint to both kernels, even for partial groups', () => {
  const options = {size:[3,5], density:9}
  const full = shaders(layout(options))
  const compact = shaders(layout({...options, compactDispatch:true}))
  const prefix = '// fge:dispatch-columns=4\n'
  assert.deepEqual(compact, {step:prefix+full.step, resolve:prefix+full.resolve})
})

test('camera culling keeps time integration unchanged and accounts for both views', () => {
  const motion = {force:'vec3f(0.)'}
  const options = {origin:[3,-10], density:16, motion}
  const full = shaders(layout(options), motion)
  const config = layout({...options, resolveCulling:{y:[-3,1],margin:.5}})
  const {step,resolve} = shaders(config,motion)
  assert.deepEqual([
    config.wakeSlots, step === full.step, full.resolve.includes('mat4x4f'), resolve.includes('{{'),
    resolve.includes('direct: mat4x4f, mirror: mat4x4f'),
    resolve.includes('/density()-vec2f(-3.0,10.0)'),
    resolve.includes('center=vec3f(centerXZ.x,-1.0,centerXZ.y)'),
    resolve.includes('extent=vec3f(0.75,2.0,0.75)'),
    resolve.includes('!edge && !intersectsClipXY(frame.direct,center,extent) && !intersectsClipXY(frame.mirror,center,extent)')
  ], [0,true,false,false,true,true,true,true,true])
})

test('camera uniforms cannot overwrite dynamic wake slots', () =>
  assert.throws(() => layout({resolveCulling:{y:[-3,1]}}), /motion.force/))
test('reject an inverted world-space height range', () =>
  assert.throws(() => layout({motion:{force:'vec3f(0.)'}, resolveCulling:{y:[2,-1]}}), /resolveCulling.y/))
test('reject a negative culling margin', () =>
  assert.throws(() => layout({motion:{force:'vec3f(0.)'}, resolveCulling:{y:[-2,1],margin:-1}}), /margin/))
test('reject a string instead of a dispatch flag', () =>
  assert.throws(() => layout({compactDispatch:'false'}), /boolean/))

test('reject fractional grid extents', () =>
  assert.throws(() => layout({size:[2,2.1]}), /whole cells/))
test('reject a time step too large for the grid', () =>
  assert.throws(() => layout({density:64, hz:149}), /hz/))
test('reject a seed on dry land', () =>
  assert.throws(() => pixels({bed: () => .2, seed:[1,1]}), /seed/))
test('reject elevations exceeding 16-bit range', () =>
  assert.throws(() => pixels({elevation: () => 2}), /elevation/))
test('reject invalid shade values', () =>
  assert.throws(() => pixels({shade: () => NaN}), /shade/))
