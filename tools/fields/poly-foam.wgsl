fn transportFoam(i:vec2i,t:f32)->f32 {
    if(all(i==vec2i(0))){return -1.-fract(t);}
    let size=foamSize();
    if(any(i>=size)){return 0.;}
    let uv=(vec2f(i)+.5)/vec2f(size);
    let p=vec2f((uv.y-.5)*5.5,1.+12.*uv.x);
    if(abs(p.x-stripCenter(p.y))>1.26*stripWidth(p.y)){return 0.;}
    let flow=currentAt(p,t);
    let stamp=textureLoad(previous,vec2i(0),0).a;
    let dt=fract(fract(t)+1.+stamp);
    let turbulence=.44+.91*noise2(p*vec2f(27.,14.)+vec2f(1.7*t,t*12.));
    let energy=clamp(flow.lip+1.2*flow.spray+.68*flow.wake,0.,1.);
    let seed=saturate(energy*turbulence);
    if(t<=0. || stamp>=0. || dt<.0005 || dt>.15){return seed;}
    let back=p-dt*flow.velocity;
    let old=foamAt(back);
    let decay=exp(-dt*(1.22+.47*noise2(p*4.)));
    let injection=1.-exp(-dt*(11.*flow.lip+7.8*flow.spray+3.25*flow.wake)*turbulence);
    return mix(old*decay,1.,injection);
}
