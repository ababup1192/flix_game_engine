fn rock(p:vec2i)->vec3f {
    return textureLoad(previous,clamp(p,vec2i(0),vec2i(textureDimensions(previous))-1),0).rgb;
}
fn shadeCrust(p:vec2i,uv:vec2f)->vec3f {
    let m=rock(p);
    let h=m.y;
    let delta=vec2f(rock(p+vec2i(-1,0)).x-rock(p+vec2i(1,0)).x,rock(p+vec2i(0,-1)).x-rock(p+vec2i(0,1)).x);
    let n=normalize(vec3f(delta*vec2f(1.,1.56),.085));
    var key=normalize(vec3f(-.43,-.69,.43));
    var strength=1.;
    var samples=24;
    var scale=1.;
    if(weatherOn()) {
        let sun=fieldSun();
        key=vec3f(sun.x,-sun.z,sun.y);
        strength=sunPower()*(1.-.74*cloudCover());
        if(fastMode()) { samples=9; }
        scale=f32(textureDimensions(previous).y)/720.;
    }
    let diffuse=max(0.,dot(n,key))*strength;
    var bloom=0.;
    for(var i=0;i<samples;i++){
        let theta=f32(i)*2.39996;
        var r=.8+.055*f32(i*i);
        if(weatherOn()) {
            let radius=f32(i)*24./f32(samples);
            r=scale*(.8+.055*radius*radius);
        }
        bloom+=rock(p+vec2i(round(r*vec2f(cos(theta),sin(theta))))).y;
    }
    bloom/=f32(samples);
    var spec=pow(max(0.,dot(n,normalize(vec3f(-.3,-.29,.86)))),12.);
    if(weatherOn()) {
        let halfVector=key+vec3f(0.,.45,.89);
        let lightAngle=max(0.,dot(n,halfVector)/max(.001,length(halfVector)));
        spec=strength*pow(lightAngle,12.);
    }
    let basalt=vec3f(.105,.127,.167)*(.24+diffuse+.93*spec)*(.52+.80*m.z);
    let lava=vec3f(1.97*h,pow(h,1.72)*.64,pow(h,3.7)*.125);
    let rockGlow=vec3f(1.,.178,.018)*(bloom*.59+bloom*bloom*.33);
    let color=basalt+rockGlow+lava;
    let vignette=1.04-.57*dot(uv-.5,uv-.5);
    return clamp(color*vignette,vec3f(0.),vec3f(1.));
}
