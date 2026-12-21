fn studio(rd:vec3f)->vec3f {
    let cold=vec3f(.12,.69,1.);
    let warm=vec3f(1.,.37,.08);
    let backdrop=mix(vec3f(.008,.014,.042),vec3f(.13,.32,.42),exp(-7.*abs(rd.y-.06)));
    let arc=abs(length(rd.xy-vec2f(.08,.024))-.315);
    let rim=smoothstep(0.,.72,rd.z)*(.85*exp(-90.*arc)+4.*(1.-smoothstep(.002,.006,arc)));
    let key=pow(max(0.,dot(rd,normalize(vec3f(-.61,.52,-.49)))),45.);
    let strip=abs(rd.x-.46*rd.y+.55);
    let softbox=(1.-smoothstep(.028,.054,strip))*smoothstep(.01,.12,rd.y)*(1.-smoothstep(.42,.47,rd.y));
    var light=vec3f(1.,.95,.89)*(6.*key+softbox*2.4);
    if(weatherOn()) {
        let sun=fieldSun();
        let cloud=cloudCover();
        let alignment=max(0.,dot(rd,sun));
        let sky=pow(alignment,15.)*.42+pow(alignment,640.)*7.2*(1.-cloud);
        let daylight=mix(vec3f(1.,.52,.22),vec3f(1.,.96,.88),smoothstep(.02,.64,sun.y));
        light+=daylight*sunPower()*(sky+.045*(1.+rd.y));
    }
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
fn traceGlass(uv:vec2f,t:f32,ior:f32)->vec4f {
    var theta=.6*t-1.45;
    if(weatherOn()) {
        // 金と銀の球が重なる領域まで回すと交差判定が破綻する。
        theta=1.52*sin((t-2.42)*.39);
    }
    let ball=vec4f(.14,1.12+.105*sin(t*1.9),.25,.93);
    let gold=vec4f(1.61*cos(theta),.48+.17*cos(t*1.8),.25+1.61*sin(theta),.30);
    let steel=vec4f(-1.43,.46,.22,.46);
    var orbit=vec4f(-1.20+.27*cos(t),1.57+.21*sin(t),.54-.40*sin(t),.188);
    if(weatherOn()) {orbit.x-=.08;}
    let shapes=array<vec4f,4>(ball,gold,steel,orbit);
    var origin=vec3f(2.75*sin((t-2.)*.18),1.48+.28*cos(t*.92),-4.18+.16*t);
    if(weatherOn()) {origin.z=-4.18+.62*sin(.26*t);}
    let front=normalize(vec3f(0.,.97,.14)-origin);
    let side=normalize(cross(vec3f(0.,1.,0.),front));
    var screen=vec2f(1.77778,-1.)*(uv-.5);
    if(weatherOn()) {screen.x=fieldAspect()*(uv.x-.5);}
    var rd=normalize(front*1.28+side*screen.x+cross(front,side)*screen.y);
    var weight=vec3f(1.);
    var sum=vec3f(0.);
    var transmitted=0.;
    var bounces=6;
    if(weatherOn() && fastMode()) {bounces=4;}
    for(var b=0;b<bounces;b++) {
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
            var glow=length(p-ball.xz+.19);
            var power=1.;
            var focus=.50;
            if(weatherOn()) {
                let sun=fieldSun();
                let lamp=ball.xz-sun.xz*(ball.y/max(.32,sun.y));
                glow=length(p-lamp);
                power=sunPower()*(1.-cloudCover())*smoothstep(.02,.32,sun.y)*smoothstep(1.,1.42,ior);
                focus=.50*1.52/ior;
            }
            var ao=1.;
            for(var j=0;j<4;j++){
                let s=shapes[j];
                ao*=1.-.82*exp(-1.4*dot(p-s.xz,p-s.xz)/(s.w*s.y));
            }
            let caustic=(exp(-66.*abs(glow-focus))+.5*exp(-6.*glow))*power;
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
                transmitted=1.;
                var f=.046+.954*pow(clamp(1.+dot(n,rd),0.,1.),5.);
                if(weatherOn()) {
                    let f0=(ior-1.)/(ior+1.);
                    f=f0*f0+(1.-f0*f0)*pow(clamp(1.+dot(n,rd),0.,1.),5.);
                    if(ior<=1.) { f=0.; }
                }
                sum+=weight*studio(r)*f;
                let inside=refract(rd,n,1./ior);
                let distance=-2.*dot(n,inside)*s.w;
                let exitPoint=point+distance*inside;
                let outNormal=normalize(exitPoint-s.xyz);
                rd=refract(inside,-outNormal,ior);
                if(weatherOn() && dot(rd,rd)<.001) {break;}
                weight*=(1.-f)*exp(-distance*vec3f(.63,.145,.081));
                if(weatherOn()) {weight*=1.-f;}
                origin=exitPoint+outNormal*.0002;
            } else {
                weight*=select(vec3f(.81,.86,.94),vec3f(1.,.58,.23),index==1);
                rd=r;
                origin=point+n*.0002;
            }
        }
    }
    let c=sum*(1.2-.56*dot(uv-.5,uv-.5));
    return vec4f(pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),vec3f(0.),vec3f(1.)),vec3f(.4545)),transmitted);
}
fn film(uv:vec2f,t:f32)->vec3f {
    if(!weatherOn()) {return traceGlass(uv,t,1.52).rgb;}
    let ior=glassIOR();
    let green=traceGlass(uv,t,ior);
    // ガラスを透過しない光線は RGB に分けても同じ方向に進む。
    if(green.a==0. || fastMode() || dispersion()<=0.) {return green.rgb;}
    let spread=.5*dispersion();
    let red=traceGlass(uv,t,max(1.,ior-spread)).r;
    let blue=traceGlass(uv,t,ior+spread).b;
    return vec3f(red,green.g,blue);
}
