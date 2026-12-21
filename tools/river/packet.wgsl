// Finite-depth gravity waves on top of the resolved long wave. The first two
// coordinates travel downstream; local velocity skews the crests for a bounded time.
fn packet(q:vec2f,t:f32)->f32 {
    let a = dot(q,vec2f(8.1,3.1))-8.64*t;
    let b = dot(q,vec2f(13.4,-6.9))-12.06*t;
    let c = dot(q,vec2f(22.3,7.7))-15.2*t;
    let d = dot(q,vec2f(31.1,-16.8))-18.6*t;
    let e = dot(q,vec2f(-4.5,18.8))-13.7*t;
    return .0048*sin(a+.48*sin(b))+.0032*sin(b+.53*cos(e))
         + .0016*sin(c+.42*sin(a))+.00084*cos(d)+.0013*cos(e);
}
