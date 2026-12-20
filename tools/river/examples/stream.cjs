// Water surface at Y=0. Positive terrain elevations form dry banks and rocks.
module.exports = {
  bed(x, z) {
    const bank = Math.abs(x - .28 * Math.sin(z)) - 3.1
    const shoal = Math.exp(-((z + .8 + .27 * Math.cos(3*x)) ** 2))
    return Math.max(bank, -1.02 + .76 * shoal)
  },
  obstacles: [
    {x: -1.3, z: -.15, radius: .6},
    {x: 1.2, z: .65, radius: .72},
    {x: .28, z: -3.25, radius: .35}
  ],
  shade: (x, z) => Math.max(0, Math.min(1, (-x + .72 * Math.sin(2*z)) * .54))
}
