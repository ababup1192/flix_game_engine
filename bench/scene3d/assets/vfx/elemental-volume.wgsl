fn rot(x:f32)->mat2x2f{return mat2x2f(cos(x),sin(x),-sin(x),cos(x));}
fn sat(x:f32)->f32{return clamp(x,0.,1.);}
fn sq(x:f32)->f32{return x*x;}
fn hash(p:vec3f)->f32{var q=fract(p*vec3f(.1031,.1030,.0973));q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
fn noise(p:vec3f)->f32{
    let i=floor(p);let f=fract(p);let k=f*f*(3.-2.*f);
    let o=vec3f(1,0,0);
    return mix(mix(mix(hash(i),hash(i+o.xyy),k.x),mix(hash(i+o.yxy),hash(i+o.xxy),k.x),k.y),
               mix(mix(hash(i+o.yyx),hash(i+o.xyx),k.x),mix(hash(i+o.yxx),hash(i+1.),k.x),k.y),k.z);
}
fn fbm(p:vec3f)->f32 {
    let q=p.yzx*2.07+vec3f(3.1,1.7,-2.2);
    return .55*noise(p)+.29*noise(q)+.16*noise(q.zxy*2.13+4.1);
}
fn sampleVolume(localPosition:vec3f, localTime:f32, emission:f32, ds:f32)->vec4f {
    let bodyCurve=volumeParams0();
    let detail=volumeParams1();
    let vapor=detail.y>.5;
    let spiral=!vapor;
    let p=localPosition*vec3f(1./detail.z,1./detail.w,-1./detail.z);
    let densityUnits=3.85/min(detail.z,detail.w);
    let tint=select(vec3f(1.,.78,.30),vec3f(.72,.97,.13),vapor);
    let seed=select(88.,62.,vapor)+f32(volumeSeed()%31u)*.005;
    let t=localTime*select(1.16,.74,vapor);let h=p.y;let r=length(p.xz);

    let lift=bodyCurve.z;let reach=bodyCurve.x;
    let top=(.40+1.30*lift)*select(1.,1.20,spiral);
    let y=h/max(.23,top);
    // Each noise octave lies in [0,1]. Bound the widest possible sheet before sampling it.
    var bodyMax:f32;
    var z=0.;var ends=0.;
    if(vapor){
        z=p.z-(-.71+1.43*bodyCurve.y)-.21*sin(p.x*3.2+t*1.18)+.17*h;
        ends=1.-smoothstep(.90,1.44,abs(p.x));
        bodyMax=(exp(-sq(z/.45))*max(0.,1.05-.78*y)+.085)*ends;
    }else{
        let center=(.105+.60*pow(sat(y),.83))*reach;
        let gap=max(0.,abs(r-center)-.13*abs(reach));
        bodyMax=exp(-sq(gap/.28))*max(0.,1.20-.66*y)+.27*exp(-r*r*5.5)*max(0.,1.-y);
    }
    let shapeMax=sat(bodyMax)*(1.36+.37*bodyMax)*(1.-smoothstep(.77,1.17,y-.086));
    if(vapor && shapeMax<.0189 && bodyMax*.24<.0349){return vec4f(0);}
    let heatMax=(1.20*shapeMax+.16*bodyMax*exp(-h*2.8))*1.12+.22*shapeMax;
    if(!vapor && shapeMax<.0119 && heatMax<.0249){return vec4f(0);}
    // Advect fine detail in the same helical coordinates as the broad eddies.
    let sweep=select(.32,2.40,spiral);
    let flow=rot(-h*sweep+t*.46)*p.xz;
    let adv=vec3f(flow.x*2.85,h*2.52-t*2.1,flow.y*2.85);
    let large=fbm(adv+vec3f(.17*seed,0,1.));
    let grain=noise(adv*3.9+large*1.45);
    let whirl=atan2(p.z,p.x)*5.-h*6.8+t*2.65+2.6*(large-.5);
    var body=0.;
    if(vapor){
        body=exp(-sq(z/(.34+.11*large)))*ends*(1.05-.78*y)+.085*sin(p.x*13.-h*5.+t)*ends;
    }else{
        let wall=(.105+.60*pow(sat(y),.83)+.13*sin(whirl))*reach;
        body=exp(-sq((r-wall)/(.16+.12*large)))*(1.20-.66*y);
        body+=.27*exp(-r*r*5.5)*(1.-y);
    }
    let window=1.-smoothstep(.77,1.17,y+.17*(large-.5));
    let shape=sat(body)*(1.49*large+.35*grain+.37*body-.49)*window;
    if(vapor){
        let clump=smoothstep(.019,.61,shape);
        let density=4.1*clump*bodyCurve.w+max(0.,body*.24*large-.035)*detail.x;
        if(density<=0.){return vec4f(0);}
        let backlight=fbm(adv+vec3f(-.54,.43,.28));
        let shadow=mix(vec3f(.011,.034,.045),vec3f(.053,.12,.036),sat(large+.25*(large-backlight)));
        let coat=smoothstep(.45,.78,large+.13*grain+1.7*(large-backlight))*(.34+.66*sat(1.-y));
        let vein=pow(.5+.5*cos(adv.y*4.9+large*14.+.6*grain),4.)*smoothstep(.34,.68,large);
        let albedo=mix(shadow,tint*.74,coat*.79);
        return vec4f(albedo+vec3f(.06,.11,.012)*vein,density*densityUnits);
    }
    let micro=fbm(vec3f(flow.x*12.0,flow.y*12.0,h*7.3-t*4.8)+vec3f(large*3.1,grain,large));
    let pleat=pow(.5+.5*cos(whirl*2.13+2.2*grain+4.0*micro),2.5);
    let torn=smoothstep(.24,.73,micro+.25*grain+.16*pleat-.20*y);
    let heat=sat((1.20*shape+.16*body*exp(-h*2.8))*(.34+.78*torn)+.22*pleat*shape);
    let ash=smoothstep(.48,.85,y+.34*(large-.5))*smoothstep(.34,.68,large);
    let rootHeat=select(.0,.10*exp(-h*3.),spiral);
    let smoke=smoothstep(.012,.36,shape)*smoothstep(.13,.69,y)*
              (1.-smoothstep(.63,1.20,y))*detail.x;
    let temp=sat(heat*.87+rootHeat+.24*(micro-.45)+.11*pleat-.17*y-.24*ash);
    var flame=mix(vec3f(.39,.021,.003),vec3f(1.65,.138,.009),smoothstep(.08,.48,temp));
    flame=mix(flame,vec3f(2.69,.83,.065),smoothstep(.44,.74,temp));
    flame=mix(flame,vec3f(3.4,2.25,.77),smoothstep(.72,.98,temp));
    let soot=mix(vec3f(.037,.029,.032),vec3f(.21,.10,.045),large);
    let f=3.7*smoothstep(.025,.65,heat)*bodyCurve.w;
    let s=smoke*2.36*(1.-.70*bodyCurve.w*heat)+1.42*ash*sat(body)*window*smoke;
    return vec4f((flame*f*emission+soot*s)/max(.0001,f+s),(f+s)*densityUnits);
}
