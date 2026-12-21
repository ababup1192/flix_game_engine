fn studio(rd:vec3f)->vec3f {
    let cold=vec3f(.12,.69,1.);
    let warm=vec3f(1.,.37,.08);
    let backdrop=mix(vec3f(.008,.014,.042),vec3f(.13,.32,.42),exp(-7.*abs(rd.y-.06)));
    let arc=abs(length(rd.xy-vec2f(.08,.024))-.315);
    let rim=smoothstep(0.,.72,rd.z)*(.85*exp(-90.*arc)+4.*(1.-smoothstep(.002,.006,arc)));
    let key=pow(max(0.,dot(rd,normalize(vec3f(-.61,.52,-.49)))),45.);
    let strip=abs(rd.x-.46*rd.y+.55);
    let softbox=(1.-smoothstep(.028,.054,strip))*smoothstep(.01,.12,rd.y)*(1.-smoothstep(.42,.47,rd.y));
    let light=vec3f(1.,.95,.89)*(6.*key+softbox*2.4);
    return backdrop+light+mix(cold,warm,smoothstep(-.22,.28,rd.x))*rim+
        warm*(2.8*exp(-26.*abs(rd.x-.77))+.38*exp(-4.*abs(rd.x-.84)));
}
fn hit(origin:vec3f,dir:vec3f,s:vec4f)->f32 {
    let d=origin-s.xyz;
    let b=dot(d,dir);
    let k=b*b-dot(d,d)+s.w*s.w;
    if(k<=0.) {return 1e3;}
    let t=-b-sqrt(k);
    return select(1e3,t,t>.0001);
}
fn film(uv:vec2f,t:f32)->vec3f {
    let theta=.6*t-1.45;
    let ball=vec4f(.14,1.12+.105*sin(t*1.9),.25,.93);
    let gold=vec4f(1.61*cos(theta),.48+.17*cos(t*1.8),.25+1.61*sin(theta),.30);
    let steel=vec4f(-1.43,.46,.22,.46);
    let orbit=vec4f(-1.20+.27*cos(t),1.57+.21*sin(t),.54-.40*sin(t),.188);
    let shapes=array<vec4f,4>(ball,gold,steel,orbit);
    var origin=vec3f(2.75*sin((t-2.)*.18),1.48+.28*cos(t*.92),-4.18+.16*t);
    let front=normalize(vec3f(0.,.97,.14)-origin);
    let side=normalize(cross(vec3f(0.,1.,0.),front));
    let screen=vec2f(1.77778,-1.)*(uv-.5);
    var rd=normalize(front*1.28+side*screen.x+cross(front,side)*screen.y);
    var weight=vec3f(1.);
    var sum=vec3f(0.);
    for(var b=0;b<6;b++) {
        var index=4;
        var nearest=select(1e3,-origin.y/rd.y,rd.y<-.0001);
        for(var i=0;i<4;i++){
            let dist=hit(origin,rd,shapes[i]);
            if(dist<nearest) {index=i;nearest=dist;}
        }
        if(nearest>=100.) {sum+=weight*studio(rd);break;}
        let point=origin+nearest*rd;
        if(index==4) {
            let p=point.xz;
            let grain=noise2(p*170.);
            let n=normalize(vec3f(.006*(grain-.5),1.,.004*(noise2(p*124.)-.5)));
            let glow=length(p-ball.xz+.19);
            var ao=1.;
            for(var j=0;j<4;j++){
                let s=shapes[j];
                ao*=1.-.82*exp(-1.4*dot(p-s.xz,p-s.xz)/(s.w*s.y));
            }
            let caustic=exp(-66.*abs(glow-.50))+.5*exp(-6.*glow);
            sum+=weight*(.012+.036*grain)*ao*vec3f(.54,.73,.99);
            sum+=weight*vec3f(.11,.64,1.)*caustic*ao;
            weight*=mix(.32,.86,pow(1.+rd.y,4.))*ao;
            rd=reflect(rd,n);
            origin=point+vec3f(0.,.0002,0.);
        } else {
            let s=shapes[index];
            let n=normalize(point-s.xyz);
            let r=reflect(rd,n);
            if(index==0 || index==3) {
                let f=.046+.954*pow(clamp(1.+dot(n,rd),0.,1.),5.);
                sum+=weight*studio(r)*f;
                let inside=refract(rd,n,1./1.52);
                let distance=-2.*dot(n,inside)*s.w;
                let exitPoint=point+distance*inside;
                let outNormal=normalize(exitPoint-s.xyz);
                rd=refract(inside,-outNormal,1.52);
                weight*=(1.-f)*exp(-distance*vec3f(.63,.145,.081));
                origin=exitPoint+outNormal*.0002;
            } else {
                weight*=select(vec3f(.81,.86,.94),vec3f(1.,.58,.23),index==1);
                rd=r;
                origin=point+n*.0002;
            }
        }
    }
    let c=sum*(1.2-.56*dot(uv-.5,uv-.5));
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),vec3f(0.),vec3f(1.)),vec3f(.4545));
}
