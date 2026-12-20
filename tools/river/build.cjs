'use strict'

const fs = require('node:fs')
const path = require('node:path')
const channel = require('./channel.cjs')
const capillaries = require('./capillaries.cjs')

function pair(values, name) {
  if (!Array.isArray(values) || values.length !== 2 || !Number.isFinite(values[0]) || !Number.isFinite(values[1])) {
    throw Error(name + ' must be a pair of finite numbers')
  }
  return values
}

function layout(options={}) {
  const origin = pair(options.origin ?? [-4, -6], 'origin')
  const size = pair(options.size ?? [8, 12], 'size')
  const sun = pair(options.sun ?? [.17, -.92], 'sun')
  const density = options.density ?? 32
  if (!Number.isInteger(density) || density < 8 || density > 128) throw Error('density must be 8..128 cells/m')
  const hz = options.hz ?? Math.max(90, Math.ceil(150 * density / 64))
  if (!Number.isInteger(hz) || hz > 1000 || hz < 150 * density / 64) {
    throw Error('hz must be an integer in [150 * density / 64, 1000] for a stable step')
  }
  const cells = size.map(v => v * density)
  if (!cells.every(Number.isInteger) || Math.min(...cells) < 8 || cells[0] > 2048 || cells[1] > 8192) {
    throw Error('size * density must give whole cells within [8,8]..[2048,8192]')
  }
  if (Math.max(...origin.map(Math.abs), ...sun.map(Math.abs)) > 1e5) throw Error('origin or sun is out of range')
  return {version:1, origin, size, cells, density, hz, sun, wakeSlots: options.motion?.force ? 0 : 15}
}

const uniforms = `struct Inputs {
    head: vec4f,
    extra: array<vec4f,15>,
}
@group(0) @binding(2) var<uniform> inputs: Inputs;`

const wakes = `fn wakes(point:vec2f)->vec3f {
    var force=vec3f(0.);
    for(var i=0;i<15;i++) {
        let impulse=inputs.extra[i];
        if(impulse.w==0. || impulse.z<=0.) {continue;}
        let d=(point-impulse.xy)/impulse.z;
        if(dot(d,d)>9.) {continue;}
        let weight=bell(d*1.7)*impulse.w*inputs.head.w;
        force+=weight*vec3f(d,.32);
    }
    return force;
}`

function decimal(n) { return Number.isInteger(n) ? String(n) + '.0' : String(n) }
function vec2(x, z) { return 'vec2f(' + decimal(x) + ',' + decimal(z) + ')' }

function visibility(x, z, density) {
  const span = Math.max(Math.abs(x), Math.abs(z))
  if (span < 1e-5) return 'return 1.;'
  const samples = [2, 5, 10].map(n => Math.max(1, Math.round(n*density/64)))
  const taps = samples.map((n, i) => {
    const delta = [Math.round(x*n/span), Math.round(z*n/span)]
    return 'let tap' + i + '=height(p+vec2i(' + delta + '))-h-' + decimal(n) + '*lift;'
  })
  return ['let lift=1./(' + decimal(span) + '*density());', ...taps,
    'return 1.-.84*smoothstep(-.012,.026,max(tap0,max(tap1,tap2)));'].join('\n    ')
}

function shaders(config, motion={}) {
  const {origin, size, cells, density, hz, sun:[x,z], wakeSlots} = config
  const units = n => Math.max(1, Math.round(n * density / 64))
  const params = {
    uniform: wakeSlots ? uniforms : '@group(0) @binding(2) var<uniform> params: vec4f;',
    functions: [motion.functions, wakeSlots ? wakes : ''].filter(Boolean).join('\n'),
    force: motion.force || 'wakes(p)',
    axis: motion.axis ?? decimal(origin[0] + size[0]/2),
    tangent: motion.tangent ?? '0.0',
    spacing: decimal(1/density), hz: decimal(hz),
    offset: vec2(-origin[0],-origin[1]), density: decimal(density),
    throat: units(42), bank: units(4), ahead: units(16), slope: units(10), toe: units(50),
    grade: decimal(density / (2 * units(10))), baseOffset: 2*cells[0],
    incident: 'vec3f(' + decimal(-x) + ',-1.0,' + decimal(-z) + ')',
    visibility: visibility(x,z,density)
  }
  const shader = name => fs.readFileSync(path.join(__dirname, name + '.wgsl.in'), 'utf8')
    .replace(/\{\{(\w+)\}\}/g, (_, key) => {
      if (!Object.hasOwn(params, key)) throw Error('Unknown WGSL parameter ' + key)
      return params[key]
    })
  const step = shader('step')
  return {step: wakeSlots ? step.replaceAll('params.', 'inputs.head.') : step, resolve: shader('resolve')}
}

function build(outDir, options={}) {
  const config = layout(options)
  const {step, resolve} = shaders(config, options.motion)
  const terrain = channel(config, options)
  const normal = capillaries()
  fs.mkdirSync(outDir, {recursive:true})
  const write = (file, data) => fs.writeFileSync(path.join(outDir, file), data)
  write('step.wgsl', step)
  write('resolve.wgsl', resolve)
  write('channel.png', terrain)
  write('capillaries.png', normal)
  write('manifest.json', JSON.stringify(config, null, 2) + '\n')
  return config
}

module.exports = {build, layout, shaders}

if (require.main === module) {
  const [, , outDir, file] = process.argv
  if (!outDir) throw Error('Usage: node tools/river/build.cjs OUT_DIR [CONFIG.cjs]')
  console.log(build(outDir, file ? require(path.resolve(file)) : {}))
}
