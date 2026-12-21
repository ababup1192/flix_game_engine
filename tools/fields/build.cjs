'use strict'
const fs = require('node:fs')
const path = require('node:path')
const presets = ['lava', 'sky', 'glass', 'meadow', 'sparks', 'valley']
const load = name => fs.readFileSync(path.join(__dirname, name + '.wgsl'), 'utf8')

// Each module ends with its standalone shot. Combined scenes reuse just the material functions.
function library(name, boundary = 'film') {
  const source = load(name)
  const end = source.indexOf('fn ' + boundary + '(')
  if (end < 0) throw new Error('Missing standalone shot in ' + name)
  return source.slice(0, end)
}

function shaders(name, {weather = false} = {}) {
  if (!presets.includes(name)) throw new Error('Unknown field ' + name)
  if (!weather && name !== 'valley') {
    // A runtime branch changes compiler rounding, even when no weather is supplied.
    const old = key => load('legacy/' + key)
    const main = body => `
@compute @workgroup_size(8,8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size=textureDimensions(previous);
    if (any(id.xy>=size)) { return; }
    let p=vec2i(id.xy);
    let uv=(vec2f(p)+.5)/vec2f(size);
    textureStore(updated,p,${body});
}
`
    return {
      step: old('common') + old(name) + main('vec4f(film(uv,params.x),1.)'),
      resolve: old('common') + (name === 'lava' ? old('crust') + main('vec4f(shadeCrust(p,uv),1.)') : main('textureLoad(previous,p,0)'))
    }
  }
  const prelude = load('common')
  const main = (body, cache = false, poly = '', alpha = '1.') => `
@compute @workgroup_size(8,8)
fn main(@builtin(global_invocation_id) id: vec3u) {
    let size=textureDimensions(previous);
    if (any(id.xy>=size)) { return; }
    ${cache ? 'if(fastMode() && !faceted()){cacheCloud(id.xy,size);return;}' : ''}
    let p=vec2i(id.xy);
    let uv=fieldUv((vec2f(p)+.5)/vec2f(size));
    ${poly ? `if(faceted()){textureStore(updated,p,vec4f(${poly},${alpha}));return;}` : ''}
    textureStore(updated,p,${body});
}
`
  const clouds = name === 'sky' || name === 'valley'
  const source = name === 'valley' ? library('sky') + load('valley-sky') : load(name)
  const channel = name === 'valley'
    ? ['poly-banks', '../river/advection', 'poly-channel'].map(load).join('\n') : ''
  const [entry, ...modules] = {
    sky: ['polySkyFilm', 'poly-sky'],
    meadow: ['polyMeadow', 'poly-sky', 'poly-banks', 'poly-land'],
    valley: ['polyValleySky', 'poly-sky', 'poly-foam'],
    glass: ['crystalFilm', 'crystal'],
    sparks: ['polySparks', 'poly-fire'],
    lava: ['polyLava', 'poly-fire']
  }[name]
  const step = prelude + channel + source + modules.map(load).join('\n') + (clouds ? load('cloud-cache') : '') +
    main('vec4f(film(uv,frame.clock.x),1.)', clouds, `${entry}(uv,frame.clock.x)`,
      name === 'valley' ? 'transportFoam(p,frame.clock.x)' : '1.')
  let project = '', color = 'textureLoad(previous,p,0).rgb'
  if (name === 'lava') {
    project = load('crust')
    color = 'shadeCrust(p,uv)'
  } else if (name === 'sky') {
    project = load('cloud-sample') + `
fn skyPixel(p:vec2i,uv:vec2f)->vec3f {
    if(fastMode()){return cloudSample(uv);}
    return textureLoad(previous,p,0).rgb;
}
`
    color = 'skyPixel(p,uv)'
  } else if (name === 'valley') {
    project = load('cloud-sample') + ['meadow','glass','sparks','lava'].map(key => library(key)).join('\n') + load('valley')
    color = 'valley(uv,frame.clock.x)'
  }
  let polyResolve = ''
  if (name === 'valley') {
    project += library('crystal', 'crystalFilm') + load('poly-fire') + load('poly-land') +
      channel + ['../river/packet', '../river/foamCells', 'poly-water', 'poly-valley'].map(load).join('\n')
    polyResolve = 'fieldDisplay(polyValley(uv,frame.clock.x))'
  } else if (clouds || name === 'lava') {
    polyResolve = 'fieldDisplay(textureLoad(previous,p,0).rgb)'
  }
  const resolve = prelude + project + main(`vec4f(fieldDisplay(${color}),1.)`, false, polyResolve)
  return {step, resolve}
}
function build(dir, name, options) {
  const pair = shaders(name, options)
  fs.mkdirSync(dir, {recursive:true})
  for (const key of ['step','resolve']) fs.writeFileSync(path.join(dir,key+'.wgsl'),pair[key])
}
if (require.main === module) {
  if (process.argv.length > 4 && process.argv[4] !== '--weather') throw new Error('Expected --weather')
  build(process.argv[2],process.argv[3],{weather: process.argv[4] === '--weather'})
}
module.exports = {build,shaders,presets}
