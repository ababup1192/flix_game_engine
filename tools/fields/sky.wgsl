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

fn skyDaylight(sun:vec3f)->vec3f {
    let noon=smoothstep(.055,.53,sun.y);
    return mix(vec3f(1.,.48,.22),vec3f(1.,.95,.89),noon)*sunPower()*smoothstep(-.1,.045,sun.y);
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
    var a=rd.x;
    if(weatherOn()) {
        let noon=smoothstep(.055,.53,sun.y);
        let direct=skyDaylight(sun);
        let air=mix(vec3f(.035,.066,.17),vec3f(.07,.30,.69),noon);
        let haze=mix(vec3f(.65,.30,.28),vec3f(.65,.83,1.),noon);
        let power=.044+.96*sunPower()*smoothstep(-.21,.10,sun.y);
        sky=mix(air,haze,exp(-elevation*(9.-5.*humidity())))*power;
        sky+=direct*(exp(-angle*2.9)+.47*exp(-angle*7.));
        let cir=rd.xz/(.07+elevation)*vec2f(.42,1.75)-windTravel()*.002+vec2f(0.,14.3);
        let wisps=.7*noise2(cir)+.3*noise2(3.51*cir);
        sky+=power*cloudCover()*smoothstep(.49,.84,wisps)*smoothstep(.04,.24,elevation)*.42;
        // 反射レイは真上や視線と直角の方角にも向く。
        a=atan2(rd.x,max(.00001,rd.z));
    } else {
        a=rd.x/rd.z;
    }
    for(var layer=2;layer>=0;layer--) {
        let z=f32(layer);
        let peak=skyRidge(a,z);
        let terrain=vec3f(.054,.052,.11)+z*vec3f(.059,.043,.054);
        let fog=.32+z*.16+(1.-smoothstep(-.06,.03,rd.y))*.17;
        var distant=mix(terrain,horizon,fog);
        if(weatherOn()) {
            distant=mix(terrain,sky,clamp(fog*(.7+.55*humidity()),0.,.93));
        }
        sky=mix(sky,distant,1.-smoothstep(-.001,.001,rd.y-peak));
    }
    let solar=1.-smoothstep(.010,.0118,angle);
    let aureole=exp(-angle*15.)+2.2*exp(-angle*66.);
    if(weatherOn()) {return sky+skyDaylight(sun)*(aureole*2.1+solar*32.);}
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
    let height=1.04+banks-p.y+1.53*(wide-.50)+1.14*(billows-.47);
    if(weatherOn()) {
        let ceiling=height+2.9*(cloudCover()-.36)+.52*(humidity()-.5);
        let base=1.31+.32*(wide-.5)-.30*humidity();
        return min(ceiling,4.*(p.y-base));
    }
    return height;
}
fn skyDetail(p:vec3f, mass:f32)->f32 {
    var q=3.42*p+vec3f(4.7,7.,-5.);
    var d=mass;
    var amp=.59;
    for(var k=0;k<5;k++) {
        if(weatherOn() && fastMode() && k>=3) {break;}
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
        if(weatherOn() && fastMode() && i>=3) {break;}
        let shadow=skyMass(p+sun*distanceToSun);
        optical+=smoothstep(-.25,.58,shadow)*distanceToSun*5.6;
        distanceToSun*=2.17;
    }
    // 厚い雲でも、多重散乱した光と空からの光はわずかに届く。
    let skylight=mix(vec3f(.018,.021,.062),vec3f(.19,.226,.35),smoothstep(.60,3.1,p.y-.61*d));
    let scatter=exp(-optical*.091)*vec3f(.46,.17,.074);
    let direct=vec3f(2.65,1.16,.47)*(.39+.96*diff+forward)*exp(-optical*.94);
    if(weatherOn()) {
        let power=skyDaylight(sun);
        let ambient=skylight*(.10+sunPower()*smoothstep(-.21,.12,sun.y));
        let beam=(.39+.96*diff+forward)*exp(-optical*.94);
        // 遮られた場所の光を推定する。散乱するたびに光量を減らし、届く距離を延ばす。
        let indirect=.23*exp(-optical*.30)+.14*exp(-optical*.09)+.065*exp(-optical*.032);
        return ambient+power*(2.59*beam+indirect);
    }
    return skylight+scatter+direct;
}

fn cloudSky(origin:vec3f,rd:vec3f,uv:vec2f,t:f32)->vec3f {
    var sun=normalize(vec3f(.374,.117,1.));
    if(weatherOn()) {sun=fieldSun();}
    let beyond=skyBeyond(rd,sun,t);
    let forward=1.17*exp(-length(rd-sun)*4.);
    var resolution=vec2f(1920.,1080.);
    var drift=vec3f(.042,.003,.011)*t;
    var extinction=10.5;
    var tr=1.;
    var light=vec3f(0.);
    var s=.025;
    var samples=106;
    var top=4.42;
    if(weatherOn()) {
        if(cloudCover()<=0.) {return beyond;}
        top=6.2;
        if(origin.y<.65) {
            if(rd.y<=0.) {return beyond;}
            s=max(s,(.65-origin.y)/rd.y);
        }
        if(origin.y>top) {
            if(rd.y>=0.) {return beyond;}
            s=max(s,(top-origin.y)/(-rd.y));
        }
        samples=select(118,56,fastMode());
        resolution=vec2f(textureDimensions(previous));
        drift=vec3f(windTravel().x,0.,windTravel().y)*.001;
        extinction*=smoothstep(0.,.31,cloudCover())*(.79+.42*humidity());
    }
    let jitter=fract(52.982*fract(dot(uv*resolution,vec2f(.06711,.00584))));
    for(var i=0;i<samples;i++) {
        if(s>25. || tr<.007) {break;}
        var stride=.028+.015*s;
        if(weatherOn()) {stride=select(.030+.021*s,.066+.044*s,fastMode());}
        let p=origin+(s+jitter*stride)*rd-drift;
        if((p.y>top && rd.y>=0.) || (weatherOn() && p.y<.65 && rd.y<=0.)) {break;}
        let mass=skyMass(p);
        if(mass < -.60) {
            // 雲底に近づく上向きの光線は密度の勾配が急なので飛び越えない。
            var skip=min(.53,-.19*mass);
            if(weatherOn() && p.y<1.6 && rd.y>0.) {skip=min(skip,.16);}
            s+=max(stride,skip);
            continue;
        }
        let density=skyDetail(p,mass);
        if(density > -.10) {
            let absorb=1.-exp(-stride*extinction*smoothstep(-.10,.43,density));
            let lit=skyLighting(p,sun,density,forward);
            let haze=vec3f(.50,.235,.175)+forward*vec3f(.43,.22,.09);
            var color=mix(lit,haze,1.-exp(-.033*s));
            if(weatherOn()) {
                let fog=skyDaylight(sun)*(.44+.37*forward)+vec3f(.03,.05,.12);
                color=mix(lit,fog,1.-exp(-(.014+.041*humidity())*s));
            }
            light+=color*(tr*absorb);
            tr*=1.-absorb;
        }
        s+=stride;
    }
    return light+tr*beyond;
}

fn film(uv:vec2f, t:f32)->vec3f {
    var cameraTime=t;
    var aspect=1.7777778;
    if(weatherOn()) {
        cameraTime=2.+4.*sin((t-2.)*.25);
        aspect=fieldAspect();
    }
    let screen=(vec2f(uv.x,1.-uv.y)-.5)*vec2f(aspect,1.);
    let origin=vec3f(1.65+.16*cameraTime,2.74+.07*sin(.61*t),-.62+.45*cameraTime);
    let front=normalize(vec3f(.022+.011*cameraTime,-.164+.014*sin(.73*t),1.));
    let right=normalize(cross(vec3f(0.,1.,0.),front));
    let rd=normalize(1.03*front+screen.x*right+screen.y*cross(front,right));
    var color=cloudSky(origin,rd,uv,t);
    color*=1.07-.52*dot(uv-.5,uv-.5);
    color=color*(2.51*color+.03)/(color*(2.43*color+.59)+.14);
    return pow(clamp(color,vec3f(0.),vec3f(1.)),vec3f(.454545));
}
