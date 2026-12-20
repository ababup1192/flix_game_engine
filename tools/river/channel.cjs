'use strict'

const project = require('./glb.cjs')
const {rgb} = require('./png.cjs')

const sat = x => Math.max(0, Math.min(1, x))

function finite(v, field) {
  if (!Number.isFinite(v)) throw Error(field + ' must be finite')
  return v
}

// Two one-dimensional passes, clamped to the edge of the grid.
function blur(a, w, h, r) {
  const b = new Float32Array(w*h), out = new Float32Array(w*h)
  for (let j=0; j<h; j++) for (let i=0; i<w; i++) {
    for (let d=-r; d<=r; d++) b[j*w+i] += a[j*w+Math.max(0,Math.min(w-1,i+d))]/(2*r+1)
  }
  for (let j=0; j<h; j++) for (let i=0; i<w; i++) {
    for (let d=-r; d<=r; d++) out[j*w+i] += b[Math.max(0,Math.min(h-1,j+d))*w+i]/(2*r+1)
  }
  return out
}

// Exclude enclosed voids under the bank mesh and inside boulders.
function flood(bed, w, h, x, z) {
  const n = w*h, connected = new Uint8Array(n), queue = new Int32Array(n)
  let head = 0, tail = 0
  function visit(k) {
    if (!connected[k] && bed[k] < 0) {
      connected[k] = 1
      queue[tail++] = k
    }
  }
  if (!(x>=0 && x<w && z>=0 && z<h && bed[z*w+x]<0)) throw Error('seed must be in open water')
  visit(z*w+x)
  while (head<tail) {
    const k = queue[head++]
    if (k%w) visit(k-1)
    if (k%w<w-1) visit(k+1)
    if (k>=w) visit(k-w)
    if (k<n-w) visit(k+w)
  }
  for (let k=0; k<n; k++) if (!connected[k] && bed[k]<0) bed[k] = .2
}

// Shallow banks reduce the effective width. Average along the channel before
// using the constriction as an acceleration and aeration mask in step.wgsl.
function throat(bed, w, h, scale, span) {
  const width = new Float32Array(h)
  for (let y=0; y<h; y++) for (let x=0; x<w; x++) {
    width[y] += sat(-bed[y*w+x]*4)/scale
  }
  return Float32Array.from(width, (_,y) => {
    let sum = 0
    for (let j=-span; j<=span; j++) sum += width[Math.max(0,Math.min(h-1,y+j))]
    return sat((4.8-sum/(span*2+1))/2.5)
  })
}

module.exports = function channel(config, options) {
  const {origin:[ox,oz], cells:[w,h], density:scale, sun:[sunX,sunZ]} = config
  const {elevation=()=>0, bed:floor, shade, seed, obstacles=[], glb} = options
  const n = w*h, bed = new Float32Array(n).fill(-1.4)
  const levels = new Uint16Array(n), occlusion = new Float32Array(n)
  for (let j=0; j<h; j++) for (let i=0; i<w; i++) {
    const x = (i+.5)/scale+ox, z = (j+.5)/scale+oz, k = j*w+i
    const y = finite(elevation(x,z),'elevation')
    const level = Math.round((y+2)*16384)
    if (y < -2 || level > 65535) throw Error('local elevation must fit the channel encoding [-2,2)')
    levels[k] = level
    if (floor) bed[k] = finite(floor(x,z),'bed')-y
    if (shade) {
      const fraction = finite(shade(x,z),'shade')
      if (fraction<0 || fraction>1) throw Error('shade must be 0..1')
      occlusion[k] = fraction
    }
  }
  for (const {x,z,radius} of obstacles) {
    if (![x,z,radius].every(Number.isFinite) || radius<=0) throw Error('Expected obstacle {x,z,radius>0}')
    const a = (x-ox)*scale-.5, b = (z-oz)*scale-.5, r = radius*scale
    for (let j=Math.max(0,Math.ceil(b-r)); j<=Math.min(h-1,b+r); j++) {
      for (let i=Math.max(0,Math.ceil(a-r)); i<=Math.min(w-1,a+r); i++) {
        if ((a-i)**2+(b-j)**2<=r*r) bed[j*w+i] = .2
      }
    }
  }

  const forest = new Float32Array(n)
  const radiance = glb ? new Float32Array(3*n) : null
  if (glb) {
    const shadow = new Float32Array(n).fill(-10)
    project(config, glb, elevation, bed, shadow, forest, radiance)
    for (let j=0; j<h; j++) for (let i=0; i<w; i++) {
      const y = elevation((i+.5)/scale+ox,(j+.5)/scale+oz)
      const col = Math.round(i-y*sunX*scale), row = Math.round(j-y*sunZ*scale)
      if (col>=0 && col<w && row>=0 && row<h && shadow[row*w+col]>y+.031) occlusion[j*w+i] = 1
    }
  }
  if (seed) flood(bed, w, h, Math.floor((seed[0]-ox)*scale), Math.floor((seed[1]-oz)*scale))

  const px = v => Math.max(1,Math.round(v*scale/64))
  const neck = throat(bed, w, h, scale, px(24))
  const blocked = Float32Array.from(bed,y => sat((y+.12)*8))
  const mask = blur(blur(blocked,w,h,px(4)),w,h,px(4))
  const projected = blur(blur(occlusion,w,h,px(3)),w,h,px(2))
  const cover = Float32Array.from(forest,f => f>0 ? 1 : 0)
  const leaves = blur(cover,w,h,2)
  const sunLen = Math.hypot(sunX,1,sunZ)
  const rows = Buffer.alloc(h*(w*12+1))
  for (let j=0; j<h; j++) for (let i=0; i<w; i++) {
    const k = j*w+i, at = j*(w*12+1)+1+i*3
    const pixel = (tile,...c) => c.forEach((x,l) => rows[at+3*w*tile+l] = Math.round(255*sat(x)))
    let wake = 0
    for (let d=px(12); d<=px(120) && d<=j; d+=px(8)) {
      wake = Math.max(wake,mask[k-d*w]*(1-d/px(135)))
    }
    pixel(0, (bed[k]+1.45)/1.65, mask[k], wake)
    pixel(1, 1-projected[k], leaves[k], cover[k])
    // GB is a 16-bit unsigned fixed point height. Decode before interpolating.
    const level = levels[k]
    pixel(2, neck[j], (level>>8)/255, (level&255)/255)

    const x = (i+.5)*2/w-1, z = (j+.5)*2/h-1, y = Math.sqrt(Math.max(0,1-x*x-z*z))
    const facing = sat((sunX*x+y+sunZ*z)/sunLen)
    const glow = 5.9*facing**74+.66*facing**8
    const sky = [1.27-.73*y+glow,1.57-.48*y+glow*.84,1.88+.19*y+glow*.60]
    const light = sky.map((v,m) => cover[k] ? radiance[3*k+m] : v)
    pixel(3, ...light.map(v => Math.sqrt(v/8)))
  }
  return rgb(4*w,h,rows)
}
