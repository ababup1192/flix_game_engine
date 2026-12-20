'use strict'

const fs = require('node:fs')

// A position-only raster cannot recover the reflected light from the canopy.
function triangles(file, names, visit) {
  const data = fs.readFileSync(file)
  if (data.toString('ascii', 0, 4) !== 'glTF' || data.readUInt32LE(4) !== 2) {
    throw Error('Expected GLB 2.0')
  }
  const len = data.readUInt32LE(12)
  const scene = JSON.parse(data.subarray(20, 20 + len).toString())
  if (data.toString('ascii', 24+len, 28+len) !== 'BIN\0') throw Error('Expected one embedded BIN chunk')
  function vectors(index) {
    const accessor = scene.accessors[index]
    const view = scene.bufferViews[accessor?.bufferView]
    if (!view || view.buffer !== 0 || view.byteStride || accessor.sparse ||
        accessor.type !== 'VEC3' || accessor.componentType !== 5126) {
      throw Error('Expected packed float VEC3 position and color streams')
    }
    const offset = (accessor.byteOffset ?? 0)
    const size = accessor.count * 12
    if (size + offset > view.byteLength) throw Error('Accessor outside GLB view')
    const start = 28 + len + (view.byteOffset ?? 0) + offset
    if (start < 0 || start + size > data.length) throw Error('View outside GLB file')
    return new Float32Array(data.buffer, data.byteOffset + start, accessor.count * 3)
  }
  for (const name of names) {
    const node = scene.nodes.find(v => v.name === name)
    if (!node || !scene.meshes[node.mesh]) throw Error('Unknown mesh node ' + name)
    if (node.matrix || node.rotation || node.scale || node.translation) {
      throw Error('Bake node transforms into vertex positions before export')
    }
    for (const mesh of scene.meshes[node.mesh].primitives) {
      if (mesh.indices !== undefined || (mesh.mode ?? 4) !== 4) throw Error('Expected unindexed triangles')
      const xyz = vectors(mesh.attributes.POSITION)
      const colors = vectors(mesh.attributes.COLOR_0)
      if (xyz.length !== colors.length || xyz.length % 9 !== 0) throw Error('Invalid triangle attributes')
      for (let k = 0; k < xyz.length; k += 9) {
        visit([k,k+3,k+6].map(i => [-xyz[i],xyz[i+1],xyz[i+2]]), colors, k)
      }
    }
  }
}

module.exports = function project(config, glb, elevation, bed, shadow, forest, radiance) {
  const {origin:[ox,oz], cells:[w,h], density:scale, sun:[sunX,sunZ]} = config
  const [px,pz] = glb.probe ?? [0,0]
  const sunLen = Math.hypot(sunX,1,sunZ)
  const world = ([x,y,z]) => [(x-ox)*scale-.5,(z-oz)*scale-.5,y]
  const sun = ([x,y,z]) => world([x-y*sunX,y,z-y*sunZ])
  function hemi([x,y,z]) {
    x -= px
    z -= pz
    const length = Math.hypot(x,y,z)
    return [(x/length+1)*w/2-.5,(z/length+1)*h/2-.5,1/length]
  }
  function raster(out, a,b,c, color) {
    const [x,y,z]=a, ax=b[0]-x, ay=b[1]-y, bx=c[0]-x, by=c[1]-y, d=ax*by-ay*bx
    if (Math.abs(d)<1e-7) return
    const i0=Math.max(0,Math.ceil(Math.min(x,b[0],c[0]))), i1=Math.min(w-1,Math.floor(Math.max(x,b[0],c[0])))
    const j0=Math.max(0,Math.ceil(Math.min(y,b[1],c[1]))), j1=Math.min(h-1,Math.floor(Math.max(y,b[1],c[1])))
    for (let j=j0; j<=j1; j++) for (let i=i0; i<=i1; i++) {
      const u=((i-x)*by-(j-y)*bx)/d, v=((j-y)*ax-(i-x)*ay)/d
      if (u < -1e-6 || v < -1e-6 || u+v > 1.000001) continue
      const k=j*w+i, depth=z+u*(b[2]-z)+v*(c[2]-z)
      if (depth > out[k]) {
        out[k]=depth
        if (color) radiance.set(color,3*k)
      }
    }
  }
  triangles(glb.path, glb.nodes, (points, colors, k) => {
    const t = points.map(([x,y,z]) => [x,y-elevation(x,z),z])
    const top = Math.max(...t.map(p=>p[1])), low = Math.min(...t.map(p=>p[1]))
    if (low<1.15) raster(bed,...t.map(world))
    if (top>0) raster(shadow,...points.map(sun))
    if (low>.08) {
      const [a,b,c]=t, [x,y,z]=b.map((v,i)=>v-a[i]), [u,v,q]=c.map((n,i)=>n-a[i])
      const nx=y*q-z*v, ny=z*u-x*q, nz=x*v-y*u
      const ndl = Math.abs(sunX*nx+ny+sunZ*nz)/(sunLen*Math.hypot(nx,ny,nz)+1e-9)
      const gain = .32+2.67*ndl
      raster(forest,...t.map(hemi),[0,1,2].map(j=>.008+gain*(colors[k+j]+colors[k+3+j]+colors[k+6+j])/3))
    }
  })
}
