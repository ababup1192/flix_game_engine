// A drifting crust rides a faster central channel. The two closest seeds
// determine the width of each cooling plate and the hot fissures between them.
fn fissure(p:vec2f)->f32 {
    let base=floor(p);
    var closest=8.;
    var second=8.;
    for(var j=-1;j<=1;j++) {
        for(var i=-1;i<=1;i++) {
            let cell=base+vec2f(f32(i),f32(j));
            let point=cell+.12+.76*vec2f(hash21(cell),hash21(cell+93.5));
            let d=dot(point-p,point-p);
            second=min(second,max(d,closest));
            closest=min(closest,d);
        }
    }
    return sqrt(second)-sqrt(closest);
}
fn film(uv:vec2f,t:f32)->vec3f {
    let depth=1./(.66+uv.y);
    let pos=vec2f((uv.x-.51)*depth*4.,2.5*depth+t*.055);
    let bend=pos.x+.28*sin(pos.y*2.4)+.11*sin(5.*pos.y+.7);
    let speed=.19+.68*exp(-2.5*bend*bend);
    let q=vec2f(pos.x+.075*sin(3.7*pos.y+1.35*t),pos.y+t*.32*speed);
    let turbulence=vec2f(noise2(q*2.7),noise2(q*2.4+47.))-.5;
    let p=q+.29*turbulence+.067*vec2f(noise2(q*12.),noise2(q*13.));
    let rough=.54*noise2(p*18.)+.25*noise2(p*42.)+.14*noise2(p*98.)+.07*noise2(p*212.);
    let ridge=fissure(p*vec2f(3.2,2.4));
    let small=fissure(p*8.1);
    let bank=smoothstep(.37,1.43,abs(bend)+.34*turbulence.y);
    let flow=noise2(p*vec2f(4.3,2.4))+.14*sin(p.y*8.+t*1.35)+.2*rough;
    let crust=ridge+.15*(rough-.5)-.44*max(flow-.42,0.)+.59*bank;
    let heat=1.-smoothstep(-.13,.16,crust);
    let fire=(heat+.36*exp(-19.*small)*(1.-bank))*(.74+.36*rough+.23*flow);
    let height=.44*smoothstep(-.055,.20,crust)+rough*.68+.35*bank+.12*small;
    return vec3f(height,fire,rough);
}
