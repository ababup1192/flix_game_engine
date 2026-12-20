// Run from the game directory. Keep the character choreography out of the solver.
const {resolve} = require('node:path')
const {elevation} = require(resolve('tools/river/reach.cjs'))

module.exports = {
  origin: [-5, -22], size: [10, 40], density: 64, hz: 150,
  sun: [.17, -.92],
  seed: [0, 0],
  elevation,
  glb: {path: 'assets/stream.glb', nodes: ['banks', 'gravel'], probe: [0, 1]},
  motion: {
    axis: '.64*sin(.34*p.y)+.25*sin(.59*p.y)',
    tangent: '.218*cos(.34*p.y)+.148*cos(.59*p.y)',
    functions: `fn wake(p:vec2f,t:f32,center:vec2f,size:f32,phase:f32)->vec3f {
    let swing=sin(6.2831853*(2.32*t+phase));
    let coast=clamp(t-18.,0.,4.);
    let z=15.3-.84*(min(t,18.)+coast-.125*coast*coast)-5.87*smoothstep(1.,11.,t)
          -1.48*smoothstep(9.3,15.3,t)+2.03*smoothstep(14.,20.,t);
    let at=z-1.92+.98*smoothstep(9.5,13.3,t)+.2*smoothstep(13.3,18.7,t)+center.y+.06*cos(1.2*t+phase);
    let bend=.64*sin(.34*at)+.25*sin(.59*at);
    let angle=.20*cos(.34*at)+.14*cos(.59*at)+.15*cos(t*1.3+phase);
    let tail=vec2f(bend+center.x*(1.-.78*smoothstep(-6.,-.4,at))+.135*sin(1.3*t+phase),at)+size*vec2f(.39*sin(angle)+.085*swing,.39*cos(angle));
    let d=(p-tail)/size;
    let f=bell(d*vec2f(7.,11.))*params.w*size;
    return vec3f(f, f*.16, f*d.x*swing);
}`,
    force: `wake(p,t,vec2f(0.),.89,0.)+.55*wake(p,t,vec2f(-.75,-1.64),.64,1.4)
               +wake(p,t,vec2f(.60,-1.08),.70,3.8)`
  }
}
