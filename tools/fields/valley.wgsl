// The sky is shared by the view, the water and both surfaces of the lens.
fn valleySky(ray:vec3f)->vec3f {
    let d=ray.xy/max(.48,abs(ray.z))*1.18;
    return cloudSample(vec2f(.5+d.x/fieldAspect(),.99-abs(d.y)/.95));
}
fn ridgeLine(x:f32,k:f32)->f32 {
    let q=vec2f(x*2.8,16.*k+3.);
    return .018+.024*k+(.044+.058*k)*smoothstep(0.,.84,abs(x+.14-.18*k))
        +.076*(noise2(q)-.46)+.061*(noise2(q*2.7)-.5)+.026*(noise2(q*8.)-.5)
        +.013*(noise2(q*23.)-.5)+.005*(noise2(q*67.)-.5);
}
fn hills(s:vec2f,c:vec3f)->vec3f {
    var color=c;
    let warmth=exp(-3.*length(s-fieldSun().xy));
    for(var i=3;i>=0;i--){
        let k=f32(i);
        let x=s.x+.16*(k-1.);
        let h=ridgeLine(x,k);
        let slope=(ridgeLine(x+.014,k)-h)*31.+.3*(noise2(s*34.)-.5);
        let face=clamp(.35+slope*.2,.0,1.);
        let detail=noise2(vec2f(90.*x,52.*s.y)+noise2(16.*s));
        let base=mix(vec3f(.009,.026,.031),vec3f(.13,.135,.205),k*.28);
        let edge=smoothstep(.118,.22,s.y+.045*detail-.031*face)*smoothstep(h-.048,h,s.y+.015*detail);
        let peak=(.10+.34*face)*vec3f(1.,.71,.50)*sunPower();
        let air=vec3f(.54,.35,.26)*(.19+.81*warmth)*(.08+k*.21);
        var shade=base*(.72+detail*.34+face*.37)+air;
        if(i>=2){shade+=peak*edge;}
        var canopy=0.;
        if(i<2){
            let u=x*(200.+88.*k);
            let id=floor(u);
            let f=hash21(vec2f(id,k));
            canopy=(.009+.026*f)*(1.-smoothstep(0.,.45,abs(fract(u)-.5)));
        }
        color=mix(color,shade*(.13+.87*sunPower()),1.-smoothstep(h+canopy-.001,h+canopy+.001,s.y));
    }
    return color;
}
fn bankDistance(p:vec2f)->f32 {
    let bend=.16*min(p.y,14.)*sin(.37*p.y-1.83)+.19*sin(p.y*.86);
    let width=1.4+.024*p.y+.17*sin(p.y*1.46);
    return abs(p.x-bend)-width+.37*(noise2(p*2.)-.5)+.19*(noise2(p*8.)-.5);
}
fn river(p:vec2f,rd:vec3f,t:f32,edge:f32)->vec3f {
    let flow=p+vec2f(.08*sin(p.y*2.+t),.94*t);
    let w=windTravel()*.19;
    let ripples=noise2(flow*vec2f(3.,9.)-w)+.42*noise2(flow*vec2f(11.,39.)-2.*w);
    let chop=.28+fieldGust(p)*.84;
    let n=normalize(vec3f(.081*(noise2(flow*8.)-.5),1.,(.51-ripples*.74)*.24*chop));
    let r=reflect(rd,n);
    let shore=smoothstep(-.42,0.,edge);
    let pebble=noise2((p+n.xz)*28.);
    let bed=mix(vec3f(.012,.064,.075),vec3f(.093,.145,.094),shore*pebble);
    let fres=.035+.965*pow(1.-saturate(-dot(n,rd)),5.);
    let glint=pow(saturate(dot(r,fieldSun())),540.)*sunPower()*(1.-cloudCover());
    var reflection=valleySky(r);
    if(r.y<.31){reflection=hills(r.xy/max(.7,r.z),reflection);}
    let foam=shore*smoothstep(.88,1.29,ripples);
    return mix(bed,reflection,clamp(.17+fres,.0,1.))+vec3f(1.,.67,.32)*glint*6.+.26*foam;
}
fn basalt(p:vec2f,t:f32)->vec3f {
    let a=p*2.1+vec2f(.0,.12*t*(1.-viscosity()));
    let q=a+.22*vec2f(noise2(a*2.),noise2(a*3.+172.));
    let f=fissure(q);
    let grit=noise2(a*25.)+.5*noise2(a*64.);
    let energy=surfaceHeat()*smoothstep(.34,.78,noise2(q*.71)+.16*grit);
    let hot=energy*(.8+.35*sin(.85*t+q.x));
    let crack=hot*(exp(-48.*f)*2.9+.29*exp(-9.*f));
    return vec3f(.034,.032,.044)*(.22+grit*1.19)*(.34+f)+vec3f(1.,.19,.018)*crack;
}
fn orbColor(p:vec3f,rd:vec3f,b:vec4f)->vec3f {
    let n=normalize(p-b.xyz);
    let ior=glassIOR();
    let ray=refract(rd,n,1./ior);
    let thickness=-2.*dot(ray,n)*b.w;
    let normal=normalize(p+ray*thickness-b.xyz);
    let outgoing=refract(ray,-normal,ior);
    let reflected=reflect(rd,n);
    let f0=(ior-1.)/(ior+1.);
    let f=f0*f0+(1.-f0*f0)*pow(saturate(1.+dot(n,rd)),5.);
    var transmit=hills(outgoing.xy/max(.4,outgoing.z),valleySky(outgoing));
    if(outgoing.y<-.05){transmit=vec3f(.032,.064,.079)+vec3f(.83,.16,.029)*exp(-19.*abs(outgoing.x+.3));}
    let sun=pow(saturate(dot(reflected,fieldSun())),300.)*sunPower();
    let rim=exp(-42.*abs(dot(n,rd)+.29));
    let glow=vec3f(.18,.91,1.)*rim+vec3f(1.,.27,.01)*pow(saturate(-n.y),8.);
    return mix(transmit*exp(-thickness*vec3f(1.34,.34,.21)),valleySky(reflected),f)+glow+vec3f(9.,6.,3.)*sun;
}
fn valley(uv:vec2f,t:f32)->vec3f {
    let origin=vec3f(.24*sin(.62*t),1.24+.06*sin(t),.38*sin(.49*t));
    let s=vec2f((uv.x-.5)*fieldAspect(),.457-uv.y);
    let rd=normalize(vec3f(s,1.18));
    let orb=vec4f(1.40,.91+.14*sin(t*1.51),3.12,.46);
    let near=hit(origin,rd,orb);
    let len=origin.y/max(.0001,-rd.y);
    let p=(origin+rd*len).xz;
    var c=vec3f(0.);
    if(near<min(100.,len)){
        c=orbColor(origin+rd*near,rd,orb);
    } else if(rd.y>=0.){
        c=hills(rd.xy/rd.z,valleySky(rd));
    } else {
        let edge=bankDistance(p);
        let haze=1.-exp(-.014*len);
        if(edge<.0){
            c=river(p,rd,t,edge);
        } else if(p.x>0. && p.y<8.){
            let rock=basalt(p,t)*(.44+.56*smoothstep(.1,.63,length(p-orb.xz)));
            c=mix(rock,meadowFar(p,t,len)*.38,smoothstep(4.,8.,p.y+.7*noise2(p)));
        } else {
            let m=noise2(p*vec2f(6.,19.));
            c=meadowFar(p,t,len)*vec3f(.53,.56,.57)*(.60+.82*m);
        }
        c=mix(c,vec3f(.19,.12,.105)*(.16+.84*sunPower()),haze);
        if(s.y>-.11){
            let a=s.x;
            let forest=-.010-.044*smoothstep(.0,.87,abs(a+.062))-.022*noise2(vec2f(a*4.,7.));
            let u=a*124.;
            let size=.018+.045*hash21(vec2f(floor(u),5.));
            let tree=size*(1.-smoothstep(.0,.54,abs(fract(u)-.5)+.09*(noise2(s*580.)-.5)));
            let shape=tree+forest+.007*noise2(vec2f(36.*a,8.));
            let fog=.36*exp(-6.*abs(a+.13))+.10;
            let foliage=vec3f(.012,.046,.034)*(.4+noise2(vec2f(75.*a,s.y*21.)))+vec3f(.20,.11,.04)*fog;
            let mask=smoothstep(forest-.017,forest+.003,s.y);
            c=mix(c,foliage,mask*(1.-smoothstep(shape-.001,shape+.001,s.y)));
            if(s.y>shape-.001){c=mix(c,hills(rd.xy/rd.z,valleySky(rd)),smoothstep(shape-.001,shape+.001,s.y));}
        }
    }
    if(s.x<.06 && s.y<.0 && near>99.){
        var cover=vec4f(0.);
        let count=select(50,25,fastMode());
        for(var i=0;i<count;i++){
            let z=1.8+f32(i)*select(.09,.18,fastMode());
            let dist=(z-origin.z)/rd.z;
            let a=origin+rd*dist;
            if(a.y<0. || cover.a>.99){break;}
            let shore=bankDistance(a.xz);
            if(a.y>.78 || shore<-.16){continue;}
            let g=meadowBlade(a.xz,a.y*1.46,t,dist,f32(i));
            let density=smoothstep(-.16,.32,shore)*smoothstep(0.,.14,a.y)*(1.-smoothstep(4.2,6.2,z));
            cover+=vec4f(g.rgb,1.)*(g.a*density*(1.-cover.a));
        }
        c=c*(1.-cover.a)+cover.rgb;
    }
    if(s.x>.0 && s.y<.22){
        let local=vec2f(s.x-.58,-s.y)*1.48;
        var fire=vec3f(0.);
        for(var i=1;i<6;i++){fire+=embers(local,t,f32(i));}
        c+=fire*select(.62,.09,near<100.)*smoothstep(0.,.32,s.x)*(1.-smoothstep(.0,.22,s.y));
    }
    c*=1.06-.50*dot(uv-.5,uv-.5);
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    return pow(saturate(c),vec3f(.454545));
}
