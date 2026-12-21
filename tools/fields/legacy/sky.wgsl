// キロメートル単位。遠景の山稜は短いショット中に視差がほとんど無い。
fn skyRidge(x:f32, layer:f32)->f32 {
    var p=vec2f(5.4*x+layer*18.07,layer*6.71+1.6);
    var ridge=0.;
    var gain=.072;
    for(var i=0;i<8;i++) {
        ridge+=gain*(1.-abs(2.*noise2(p)-1.));
        p=vec2f(.81*p.x-.59*p.y,.59*p.x+.81*p.y)*2.11+vec2f(9.1,13.8);
        gain*=.51;
    }
    return ridge-.095+.036*layer;
}

fn skyBeyond(rd:vec3f, sun:vec3f, t:f32)->vec3f {
    let angle=length(rd-sun);
    let elevation=max(rd.y,0.);
    let cold=vec3f(.042,.125,.285);
    let warm=vec3f(1.35,.52,.20);
    let horizon=mix(vec3f(.62,.32,.37),warm,exp(-angle*1.8));
    var sky=mix(cold,horizon,exp(-elevation*7.3));
    sky+=vec3f(.55,.27,.11)*exp(-angle*3.6);
    // 巻雲の引き伸ばされた雲筋。薄い層ほど地平線の霞に溶け込む。
    var cirrus=rd.xz/(.07+elevation)*vec2f(.42,1.75)+vec2f(.025*t,14.3);
    cirrus.y+=1.75*noise2(cirrus*.63);
    let veil=noise2(cirrus)*.5+noise2(2.41*cirrus)*.28+noise2(cirrus*5.03)*.15+noise2(cirrus*11.79)*.07;
    sky+=vec3f(.82,.42,.24)*smoothstep(.49,.84,veil)*smoothstep(.04,.24,elevation)*.48;
    let a=rd.x/rd.z;
    for(var layer=2;layer>=0;layer--) {
        let z=f32(layer);
        let peak=skyRidge(a,z);
        let terrain=vec3f(.054,.052,.11)+z*vec3f(.059,.043,.054);
        let fog=.32+z*.16+(1.-smoothstep(-.06,.03,rd.y))*.17;
        let distant=mix(terrain,horizon,fog);
        sky=mix(sky,distant,1.-smoothstep(-.001,.001,rd.y-peak));
    }
    let solar=1.-smoothstep(.010,.0118,angle);
    let aureole=exp(-angle*15.)+2.2*exp(-angle*66.);
    return sky+vec3f(1.,.50,.18)*aureole*2.45+vec3f(32.,21.,11.)*solar;
}

// 密度場の低周波成分は、長い距離を進む光の遮蔽にも使う。
fn skyMass(p:vec3f)->f32 {
    let left=p.xz-vec2f(-1.83,7.6);
    let right=p.xz-vec2f(6.66,6.51);
    let crest=p.xz-vec2f(1.12,1.68);
    let belt=p.xz-vec2f(-3.,4.55);
    let banks=2.08*exp(-dot(left,left)*.158)+1.47*exp(-dot(right,right)*.28)
        +.73*exp(-dot(crest,crest)*.23)+1.08*exp(-dot(belt,belt)*.39);
    let wide=noise3(p*.54+vec3f(3.5,6.2,1.1));
    let billows=noise3(1.48*p+vec3f(8.1,-2.4,5.9));
    return 1.04+banks-p.y+1.53*(wide-.50)+1.14*(billows-.47);
}
fn skyDetail(p:vec3f, mass:f32)->f32 {
    var q=3.42*p+vec3f(4.7,7.,-5.);
    var d=mass;
    var amp=.59;
    for(var k=0;k<5;k++) {
        d+=amp*(noise3(q)-.52);
        q=2.16*vec3f(.80*q.z-.60*q.x,.60*q.z+.80*q.x,q.y)+vec3f(6.,1.6,2.42);
        amp*=.51;
    }
    return d;
}
fn skyLighting(p:vec3f, sun:vec3f, d:f32, forward:f32)->vec3f {
    let near=p+sun*.092;
    let m=skyMass(near);
    let local=skyDetail(near,m);
    let diff=clamp(.55+(d-local)*2.5,0.,1.);
    var optical=.92*smoothstep(-.10,.48,local);
    var distanceToSun=.235;
    for(var i=0;i<5;i++) {
        let shadow=skyMass(p+sun*distanceToSun);
        optical+=smoothstep(-.25,.58,shadow)*distanceToSun*5.6;
        distanceToSun*=2.17;
    }
    // 厚い雲でも、多重散乱した光と空からの光はわずかに届く。
    let skylight=mix(vec3f(.018,.021,.062),vec3f(.19,.226,.35),smoothstep(.60,3.1,p.y-.61*d));
    let scatter=exp(-optical*.091)*vec3f(.46,.17,.074);
    let direct=vec3f(2.65,1.16,.47)*(.39+.96*diff+forward)*exp(-optical*.94);
    return skylight+scatter+direct;
}

fn film(uv:vec2f, t:f32)->vec3f {
    let screen=(vec2f(uv.x,1.-uv.y)-.5)*vec2f(1.7777778,1.);
    let origin=vec3f(1.65+.16*t,2.74+.07*sin(.61*t),-.62+.45*t);
    let front=normalize(vec3f(.022+.011*t,-.164+.014*sin(.73*t),1.));
    let right=normalize(cross(vec3f(0.,1.,0.),front));
    let rd=normalize(1.03*front+screen.x*right+screen.y*cross(front,right));
    let sun=normalize(vec3f(.374,.117,1.));
    let beyond=skyBeyond(rd,sun,t);
    let forward=1.17*exp(-length(rd-sun)*4.);
    let jitter=fract(52.982*fract(dot(uv*vec2f(1920.,1080.),vec2f(.06711,.00584))));
    var tr=1.;
    var light=vec3f(0.);
    var s=.025;
    for(var i=0;i<106;i++) {
        if(s>25. || tr<.007) {break;}
        let stride=.028+.015*s;
        let p=origin+(s+jitter*stride)*rd-vec3f(.042,.003,.011)*t;
        if(p.y>4.42) {break;}
        let mass=skyMass(p);
        if(mass < -.60) {
            s+=max(stride,min(.53,-.19*mass));
            continue;
        }
        let density=skyDetail(p,mass);
        if(density > -.10) {
            let absorb=1.-exp(-stride*10.5*smoothstep(-.10,.43,density));
            let lit=skyLighting(p,sun,density,forward);
            let haze=vec3f(.50,.235,.175)+forward*vec3f(.43,.22,.09);
            let color=mix(lit,haze,1.-exp(-.033*s));
            light+=color*(tr*absorb);
            tr*=1.-absorb;
        }
        s+=stride;
    }
    var color=light+tr*beyond;
    color*=1.07-.52*dot(uv-.5,uv-.5);
    color=color*(2.51*color+.03)/(color*(2.43*color+.59)+.14);
    return pow(clamp(color,vec3f(0.),vec3f(1.)),vec3f(.454545));
}
