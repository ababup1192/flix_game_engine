// Periodic tangent slopes for the three mip-filtered water octaves.
// Integer wave vectors make the values and their derivatives continuous at the seam.
const {rgb} = require('./png.cjs')

module.exports = function capillaries() {
  const N = 512, count = N * N
  const {cos, sin, PI, round, hypot} = Math
  let state = 0x52d8615
  function random() {
    state = (Math.imul(1664525, state) + 1013904223) >>> 0
    return state / 4294967296
  }
  const dx = new Float32Array(count), dz = new Float32Array(count)
  const table = new Float32Array(N)
  // A wide distribution of wavelengths, with shorter spacings along the current.
  for (let k = 0; k < 720; k++) {
    const angle = random() * PI
    const cycles = 12 * 5.7 ** random()
    const x = round(cycles * cos(angle) * .82), z = round(cycles * sin(angle) * 1.14)
    const phase = 2 * PI * random()
    const amplitude = (.48 + random()) / hypot(x,z)
    for (let i=0; i<N; i++) table[i] = amplitude * cos(phase + 2*PI*i/N)
    for (let j=0, i=0; j<N; j++) {
      for (let a=0, p=j*z; a<N; a++, i++, p+=x) {
        const slope = table[p & (N-1)]
        dx[i] += slope*x
        dz[i] += slope*z
      }
    }
  }
  let energy = 0
  for (let i=0; i<count; i++) energy += dx[i]**2 + dz[i]**2
  const scale = .455/Math.sqrt(energy/count)
  const rows = Buffer.alloc((1+N*3)*N)
  for (let i=0; i<count; i++) {
    const x = dx[i]*scale, z = dz[i]*scale, len = hypot(x,z,1)
    const off = 1 + i*3 + Math.floor(i/N)
    rows[off] = round(127.5*(1 + x/len))
    rows[off+1] = round(127.5*(1 + z/len))
    rows[off+2] = round(127.5*(1 + 1/len))
  }
  return rgb(N, N, rows)
}
