// 正二十面体の向かい合う二面を一組にする。球面法線を丸めると輪郭と出射位置が一致しない。
const crystalPlanes=array<vec3f,10>(
    vec3f(.57735027,.57735027,.57735027),vec3f(.57735027,-.57735027,.57735027),
    vec3f(.57735027,.57735027,-.57735027),vec3f(.57735027,-.57735027,-.57735027),
    vec3f(0.,.35682209,.93417236),vec3f(0.,-.35682209,.93417236),
    vec3f(.93417236,0.,.35682209),vec3f(.93417236,0.,-.35682209),
    vec3f(.35682209,.93417236,0.),vec3f(-.35682209,.93417236,0.));
const crystalInradius=.79465447;

fn crystalAxes(s:vec4f)->mat3x3f {
    let time=frame.clock.x;
    let a=.31*time+2.14*s.w;
    let b=.28+.13*sin(time*.76+s.w);
    let x=vec3f(cos(a),0.,sin(a));
    let z=vec3f(-sin(a),0.,cos(a));
    let y=vec3f(0.,1.,0.);
    return mat3x3f(x,y*cos(b)+z*sin(b),z*cos(b)-y*sin(b));
}

// 映り込みと全反射を同じ形で追えるよう、内部からは出口の外向き法線を返す。
fn crystalHit(ro:vec3f,rd:vec3f,s:vec4f)->vec4f {
    let miss=vec4f(0.,0.,0.,1e3);
    let v=ro-s.xyz;
    let along=dot(v,rd);
    if(dot(v,v)-min(along,0.)*min(along,0.)>s.w*s.w){return miss;}
    let basis=crystalAxes(s);
    let p=v*basis;
    let d=rd*basis;
    let h=s.w*crystalInradius;
    var enter=vec4f(0.,0.,0.,-1e3);
    var leave=miss;
    for(var i=0;i<10;i++){
        let axis=crystalPlanes[i];
        let rate=dot(d,axis);
        let normal=select(-axis,axis,rate>0.);
        let offset=dot(p,normal);
        if(abs(rate)<1e-7) {
            if(abs(offset)>h){return miss;}
            continue;
        }
        let a=(-h-offset)/abs(rate);
        let b=(h-offset)/abs(rate);
        if(a>enter.w){enter=vec4f(-normal,a);}
        if(b<leave.w){leave=vec4f(normal,b);}
        if(enter.w>leave.w || leave.w<=0.){return miss;}
    }
    let face=select(leave,enter,enter.w>0.);
    return vec4f(basis*face.xyz,face.w);
}

fn crystalEdge(point:vec3f,s:vec4f)->f32 {
    let p=(point-s.xyz)*crystalAxes(s);
    var nearest=0.;
    var second=0.;
    for(var i=0;i<10;i++){
        let projected=abs(dot(p,crystalPlanes[i]));
        second=max(second,min(projected,nearest));
        nearest=max(nearest,projected);
    }
    let width=max(.003*s.w,1.9/f32(textureDimensions(previous).y));
    return 1.-smoothstep(0.,width,nearest-second);
}

fn crystalFilm(uv:vec2f,t:f32)->vec3f {
    let theta=1.52*sin((t-2.42)*.39);
    let center=vec4f(.14,1.12+.105*sin(t*1.9),.25,.93);
    let shapes=array<vec4f,4>(center,
        vec4f(1.61*cos(theta),.48+.17*cos(t*1.8),.25+1.61*sin(theta),.30),
        vec4f(-1.43,.46,.22,.46),
        vec4f(-1.28+.27*cos(t),1.57+.21*sin(t),.54-.40*sin(t),.188));
    var ro=vec3f(2.75*sin((t-2.)*.18),1.48+.28*cos(t*.92),-4.18+.62*sin(.26*t));
    let front=normalize(vec3f(0.,.97,.14)-ro);
    let side=normalize(cross(vec3f(0.,1.,0.),front));
    let screen=vec2f(fieldAspect(),-1.)*(uv-.5);
    var rd=normalize(front*1.28+side*screen.x+cross(front,side)*screen.y);
    let ior=glassIOR();
    let f=(ior-1.)/(ior+1.);
    var tint=vec3f(1.);
    var light=vec3f(0.);
    for(var bounce=0;bounce<4;bounce++){
        var index=4;
        var face=vec4f(0.,1.,0.,select(1e3,-ro.y/rd.y,rd.y<-.0001));
        for(var i=0;i<4;i++){
            let candidate=crystalHit(ro,rd,shapes[i]);
            if(candidate.w<face.w){index=i;face=candidate;}
        }
        if(face.w>=100.){break;}
        var pos=ro+rd*face.w;
        let n=face.xyz;
        let r=reflect(rd,n);
        if(index==4) {
            var ao=1.;
            for(var j=0;j<4;j++){
                let q=shapes[j];
                let offset=pos.xz-q.xz;
                ao*=1.-.84*exp(-1.52*dot(offset,offset)/(q.w*q.y));
            }
            let sun=fieldSun();
            let offset=pos.xz-center.xz+sun.xz*center.y/max(.48,sun.y);
            let projected=offset*turn(.31*t);
            let d=abs(projected);
            let radius=max(d.y,.866025*d.x+.5*d.y);
            let caustic=(exp(-39.*abs(radius-.37))+.23*exp(-4.*radius))*
                sunPower()*(1.-cloudCover())*smoothstep(1.,1.42,ior);
            light+=tint*ao*(vec3f(.013,.024,.048)+caustic*vec3f(.04,.73,.86));
            tint*=ao*mix(.29,.83,pow(saturate(1.+rd.y),4.));
            rd=r;
            ro=pos+n*.0002;
            continue;
        }
        let s=shapes[index];
        let edge=crystalEdge(pos,s);
        light+=tint*vec3f(.60,.92,1.)*edge*(.22+.62*abs(dot(n,fieldSun())));
        if(index==1 || index==2){
            tint*=select(vec3f(.76,.91,.96),vec3f(1.,.55,.16),index==1);
            light+=tint*(.015+.11*max(n.y,0.));
            rd=r;
            ro=pos+n*.0002;
            continue;
        }
        let fresnel=f*f+(1.-f*f)*pow(saturate(1.+dot(n,rd)),5.);
        let fill=.07+.24*max(0.,n.y)+.18*max(0.,dot(n,fieldSun()));
        light+=tint*(studio(r)*fresnel+fill*vec3f(.014,.47,.52));
        tint*=1.-fresnel;
        rd=refract(rd,n,1./ior);
        var exited=false;
        for(var j=0;j<select(5,3,fastMode());j++){
            let inside=pos+rd*.00005;
            let farFace=crystalHit(inside,rd,s);
            if(farFace.w>=1e3){break;}
            pos=inside+rd*farFace.w;
            tint*=exp(-vec3f(1.16,.17,.22)*farFace.w);
            let outRay=refract(rd,-farFace.xyz,ior);
            if(dot(outRay,outRay)>.5){
                rd=outRay;
                ro=pos+farFace.xyz*.0002;
                exited=true;
                break;
            }
            rd=reflect(rd,farFace.xyz);
            light+=tint*vec3f(.01,.16,.21)*(.32+.67*abs(farFace.xyz.y));
        }
        if(!exited){
            tint*=.13;
            break;
        }
    }
    let c=light+tint*studio(rd);
    return pow(saturate(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14)),vec3f(.454545));
}
