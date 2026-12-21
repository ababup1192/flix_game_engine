'use strict'
const {test} = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {build, presets, shaders} = require('./build.cjs')

test('all effects export one pair of 8x8 kernels with bounds checks', t => {
  const out = fs.mkdtempSync(path.join(os.tmpdir(),'fields-'))
  t.after(() => fs.rmSync(out, {recursive:true,force:true}))
  for (const name of presets) {
    build(out,name)
    for (const pass of ['step','resolve']) {
      const code = fs.readFileSync(path.join(out,pass+'.wgsl'),'utf8')
      assert.equal(code.match(/@compute @workgroup_size\(8,8\)/g)?.length,1)
      assert.match(code,/any\(id.xy>=size\)/)
      assert.equal(code.includes('shadeCrust('),name==='lava' && pass==='resolve')
    }
  }
})
test('asset names must be known presets', () => assert.throws(() => shaders('../river/step'), /Unknown field/))
test('the five existing presets keep their original interface unless weather is requested', () => {
  for (const key of ['lava','sky','meadow','glass','sparks']) {
    const legacy = shaders(key)
    assert.deepEqual(shaders(key,{weather:false}),legacy)
    for (const pass of Object.values(legacy)) {
      assert.match(pass,/var<uniform> params: vec4f/)
      assert.doesNotMatch(pass,/FieldFrame/)
    }
  }
})

test('both passes receive the same versioned weather block, including the combined valley', () => {
  const fields = ['clock','display','wind','sun','air','contact','material']
  for (const key of presets) {
    for (const pass of Object.values(shaders(key,{weather:true}))) {
      const frame = pass.match(/struct FieldFrame \{([^}]+)\}/)[1]
      assert.deepEqual([...frame.matchAll(/(\w+): vec4f/g)].map(m=>m[1]),fields)
      const functions = [...pass.matchAll(/\bfn (\w+)\(/g)].map(m=>m[1])
      assert.equal(new Set(functions).size, functions.length)
      assert.equal(functions.filter(f=>f==='main').length,1)
    }
  }
})

test('faceted shading leaves the camera ray continuous and uses material-specific geometry', () => {
  const entry = {valley:'polyValleySky', meadow:'polyMeadow', glass:'crystalFilm',
    sky:'polySkyFilm', lava:'polyLava', sparks:'polySparks'}
  for (const name of presets) {
    const {step,resolve} = shaders(name,{weather:true})
    const mapping = step.slice(step.indexOf('fn fieldUv('),step.indexOf('fn fieldDisplay('))
    assert.doesNotMatch(mapping,/faceted\(|style\s*==\s*4/)
    assert.match(mapping,/style\s*==\s*5/)
    assert.ok(step.includes('if(faceted()){textureStore(updated,p,vec4f('+entry[name]+'('))
    if(name==='valley'){
      for (const fn of ['faceDistance','crystalHit','riverVertex','groundHeight']) {
        assert.ok(resolve.includes('fn '+fn+'('))
      }
    }
  }
})

test('the valley shares river transport, wave and foam kernels without enabling them in other scenes', () => {
  const river = require('../river/build.cjs')
  const source = river.shaders(river.layout())
  const valley = shaders('valley', {weather:true})
  for (const [name, from, to] of [
    ['advection','step','step'], ['packet','step','resolve'], ['foamCells','resolve','resolve']
  ]) {
    const code = fs.readFileSync(path.join(__dirname,'../river',name+'.wgsl'),'utf8').trim()
    assert.ok(source[from].includes(code),name)
    assert.ok(valley[to].includes(code),name)
  }
  for (const name of presets.filter(p=>p!=='valley')) {
    for (const pass of Object.values(shaders(name,{weather:true}))) {
      assert.doesNotMatch(pass,/transportFoam|foamAt|currentAt/)
    }
  }
})
