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
    var pos=vec2f((uv.x-.51)*depth*4.,2.5*depth+t*.055);
    if(weatherOn()) {
        pos=vec2f((uv.x-.51)*depth*2.25*fieldAspect(),2.5*depth+.38*sin(.15*t));
    }
    let bend=pos.x+.28*sin(pos.y*2.4)+.11*sin(5.*pos.y+.7);
    let speed=.19+.68*exp(-2.5*bend*bend);
    var q=vec2f(pos.x+.075*sin(3.7*pos.y+1.35*t),pos.y+t*.32*speed);
    if(weatherOn()) {
        // 長時間の再生で流速差が模様を引き伸ばし続けないよう、蛇行に沿う座標に変換する。
        let shear=1.-viscosity();
        let center=smoothstep(.20,.83,speed);
        q=vec2f(bend+.07*(1.-center)*sin(pos.y*4.+t),pos.y+.23*t);
        q.x+=.06*shear*sin(5.*q.y+1.05*t);
        q.y+=.27*(1.-center)*sin(2.4*pos.y-.71*t)+.16*shear*sin(.86*t+3.*bend);
    }
    let turbulence=vec2f(noise2(q*2.7),noise2(q*2.4+47.))-.5;
    let p=q+.29*turbulence+.067*vec2f(noise2(q*12.),noise2(q*13.));
    let rough=.54*noise2(p*18.)+.25*noise2(p*42.)+.14*noise2(p*98.)+.07*noise2(p*212.);
    let ridge=fissure(p*vec2f(3.2,2.4));
    var small=.2;
    if(!weatherOn() || !fastMode()) { small=fissure(p*8.1); }
    let bank=smoothstep(.37,1.43,abs(bend)+.34*turbulence.y);
    let flow=noise2(p*vec2f(4.3,2.4))+.14*sin(p.y*8.+t*1.35)+.2*rough;
    var crust=ridge+.15*(rough-.5)-.44*max(flow-.42,0.)+.59*bank;
    var energy=1.;
    if(weatherOn()) {
        let chill=(1.-surfaceHeat())*(.25+.35*bank);
        let gust=fieldGust(pos);
        crust+=chill+.12*(viscosity()-.5)-.09+.045*(gust-.5);
        energy=surfaceHeat()*(1.36-.16*bank-.09*gust);
    }
    let heat=1.-smoothstep(-.13,.16,crust);
    let fire=(heat+.36*exp(-19.*small)*(1.-bank))*(.74+.36*rough+.23*flow)*energy;
    let height=.44*smoothstep(-.055,.20,crust)+rough*.68+.35*bank+.12*small;
    return vec3f(height,fire,rough);
}
