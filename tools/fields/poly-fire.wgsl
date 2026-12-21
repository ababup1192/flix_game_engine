// Each basalt plate has a bevel and a hot seam. Positions are relative to the flow.
fn polyBasalt(pos:vec2f,t:f32)->vec3f {
    let q=pos+vec2f(.09*sin(pos.y*1.6+t),t*.85*(1.-.74*viscosity()));
    let tile=floor(q);
    var d0=8.;
    var d1=8.;
    var v=vec2f(0.);
    var tone=0.;
    for(var i=0;i<9;i++){
        let cell=tile+vec2f(f32(i%3),f32(i/3))-1.;
        let key=hash21(cell);
        let offset=q-cell-.11-.78*vec2f(key,hash21(cell+67.));
        let d=dot(offset,offset);
        if(d<d0){d1=d0;d0=d;v=offset;tone=key;}
        else{d1=min(d1,d);}
    }
    let hot=surfaceHeat()*(.78+.24*sin(.78*t+tone*8.));
    let gap=d1-d0;
    let stripe=step(v.x,.65*v.y-.11);
    let rock=vec3f(.036,.027,.068)*(.36+1.7*tone+.68*stripe);
    let lip=vec3f(.26,.075,.055)*step(gap,.15)*(.6+.4*stripe);
    let glow=vec3f(1.6,.165,.015)*exp(-13.*gap)*hot;
    let vein=vec3f(2.,.82,.05)*step(gap,.045*hot)*hot;
    return rock+lip*hot+glow+vein;
}
fn polyLava(uv:vec2f,t:f32)->vec3f {
    let p=vec2f((uv.x-.5)*fieldAspect(),1.)/(.57+uv.y);
    let c=polyBasalt(p*vec2f(6.8,10.),t);
    return pow(c/(.60+c),vec3f(.49));
}
fn coalSparks(pos:vec2f,t:f32)->vec3f {
    var c=vec3f(0.);
    for(var l=0;l<5;l++){
        let k=f32(l);
        let adv=pos-vec2f(.021*windTravel().x+.05*sin(t*1.4+k),(.24+.038*k)*t);
        let q=adv*vec2f(11.,6.)+42.*k;
        let id=floor(q);
        let h=hash21(id);
        if(h>.33){continue;}
        let r=hash21(id+17.);
        let d=fract(q)-vec2f(.19+.62*r,.19+1.8*h);
        let u=abs(d.x-d.y*(.27+.04*fieldWind().x))*1.3+abs(d.y);
        let spark=(1.-smoothstep(.035,.051,u/(.47+r)))+.25*exp(-22.*u);
        c+=mix(vec3f(1.8,.19,.03),vec3f(2.,1.35,.29),r)*spark;
    }
    return c*surfaceHeat();
}
fn polySparks(uv:vec2f,t:f32)->vec3f {
    let p=vec2f((uv.x-.5)*fieldAspect(),1.-uv.y);
    let heat=surfaceHeat();
    let x=p.x-.032*p.y*fieldWind().x;
    let plume=exp(-3.8*abs(x)-2.5*p.y);
    var c=vec3f(.008,.016,.041)+vec3f(1.25,.13,.018)*plume*heat;
    for(var i=0;i<12;i++){
        let f=f32(i);
        let dx=x+.55-.1*f-.024*sin(2.*t+f);
        let h=.12+.28*(1.-abs(f-5.5)/6.)+.08*sin(5.*t+f);
        let u=abs(dx-.07*p.y*sin(f*14.))/.109+p.y/h;
        if(u<1.){c+=vec3f(1.5,.14+.47*step(u,.67),.026)*heat;}
    }
    c+=coalSparks(p,t)*1.7;
    return pow(c/(.76+c),vec3f(.48));
}
