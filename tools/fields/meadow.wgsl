// Leeward folds in the foreground are short. Distant hills rise above them.
fn meadowLevel(p:vec2f)->f32 {
    let low=1.38*sin(dot(p,vec2f(.118,.09))-1.2)
        +.75*sin(dot(p,vec2f(-.101,.165))+1.26)
        +.36*sin(dot(p,vec2f(.180,.135))+.23)-.045*p.y+.49;
    let high=3.6+3.2*sin(dot(p,vec2f(.067,.026))-1.57)
        +1.60*sin(dot(p,vec2f(.08,-.062)))+.49*sin(dot(p,vec2f(-.122,.126)));
    return mix(low,high,smoothstep(24.,58.,p.y));
}

// 太陽へ向くレイを空と草地で共用し、雲の移動と落ち影の向きを揃える。
fn meadowClouds(p:vec2f, direction:vec3f)->f32 {
    let ray=direction.xz/(max(0.,direction.y)+.045);
    let q=(ray+(p-windTravel())/150.)*vec2f(1.13,.84)-vec2f(0.,7.2);
    var mass=.52*noise2(q)+.26*noise2(2.3*q);
    if(fastMode()) {
        mass+=.14;
    } else {
        mass+=.13*noise2(5.2*q)+.09*noise2(14.1*q)+.05*noise2(q*31.);
    }
    return smoothstep(.49,.64,mass+.72*(cloudCover()-.5))*smoothstep(0.,.13,cloudCover());
}

fn meadowSunColor()->vec3f {
    let noon=smoothstep(.04,.48,fieldSun().y);
    return mix(vec3f(1.28,.64,.37),vec3f(1.),noon)*sunPower()*smoothstep(-.13,.08,fieldSun().y);
}

fn meadowSky(rd:vec3f, t:f32)->vec3f {
    let y=max(rd.y,0.);
    var sun=normalize(vec3f(.95,.57,.72));
    if(weatherOn()) {sun=fieldSun();}
    let glare=pow(max(dot(rd,sun),0.),12.);
    let blue=mix(vec3f(.70,.88,.98),vec3f(.046,.30,.63),smoothstep(.015,.43,y));
    var color=blue+vec3f(.72,.53,.33)*glare;
    let q=rd.xz/(y+.045)*vec2f(1.13,.84)-vec2f(.022*t,7.2);
    var clouds=.52*noise2(q)+.26*noise2(2.3*q)+.13*noise2(5.2*q)+.09*noise2(14.1*q);
    clouds+=.05*(noise2(q*31.)-.5);
    let cloudColor=mix(vec3f(.67,.75,.85),vec3f(1.18,1.15,1.07),smoothstep(.48,.75,clouds));
    color=mix(color,cloudColor,smoothstep(.49,.64,clouds)*smoothstep(.055,.19,y));
    var a=rd.x;
    if(weatherOn()) {
        let cover=meadowClouds(vec2f(0.),rd);
        let daylight=meadowSunColor();
        let dusk=1.-smoothstep(.04,.48,sun.y);
        let horizon=mix(blue,vec3f(.93,.36,.17),dusk*exp(-y*5.));
        let skyGlow=glare*(.3+1.5*dusk)+18.*(1.-smoothstep(.009,.011,length(rd-sun)));
        let overcast=vec3f(.51,.62,.77)*(.6+.43*humidity());
        color=horizon*(.05+.90*daylight)+daylight*skyGlow;
        color=mix(color,overcast*(.17+.95*daylight)+.26*glare*daylight,cover*smoothstep(.025,.17,y));
        a=atan2(rd.x,max(.00001,rd.z));
    } else {
        a=rd.x/rd.z;
    }
    for(var k=2;k>=0;k--) {
        let layer=f32(k);
        var point=vec2f(4.3*a+8.5*layer,layer*4.51+31.7);
        var ridge=.012+.048*layer+.035*sin(5.7*a+layer*1.53);
        var strength=.094;
        for(var i=0;i<8;i++) {
            ridge+=strength*(.69-abs(2.*noise2(point)-1.));
            point=vec2f(point.x*.87-point.y*.49,point.x*.49+point.y*.87)*2.12+2.31;
            strength*=.54;
        }
        let slope=noise2(vec2f(a*42.-y*60.,rd.y*12.+layer*3.));
        let exposed=smoothstep(.170,.232,y+.022*(slope-.6));
        let rock=mix(vec3f(.048,.152,.125),vec3f(.21,.31,.42),layer*.5);
        let shade=mix(rock*(.65+.55*slope),vec3f(.81,.86,.90),exposed);
        let air=clamp(.12+.14*layer+.22*(1.-smoothstep(.02,.16,y)),.0,.85);
        var mountain=mix(shade,vec3f(.59,.78,.88),air)+glare*.30;
        if(weatherOn()) {
            mountain=mix(shade*(.1+.85*meadowSunColor()),color,clamp(air*(.6+.9*humidity()),0.,.94));
        }
        color=mix(color,mountain,1.-smoothstep(-.001,.001,rd.y-ridge));
    }
    return color;
}

fn meadowWind(p:vec2f, t:f32)->f32 {
    if(weatherOn()) {
        return fieldGust(p);
    }
    let gust=1.51*p.x+.73*p.y-4.2*t+3.2*noise2(.39*p-.36*t);
    return .50+.33*sin(gust)+.17*sin(.53*gust-.64*p.y+1.9*t);
}

fn meadowLight(p:vec2f,t:f32)->f32 {
    if(weatherOn()) {
        let sun=fieldSun();
        let slope=(meadowLevel(p+.47*sun.xz)-meadowLevel(p))/.47;
        let direct=clamp(.46+.93*sun.y-1.15*slope,0.,1.42);
        let sky=.06+.26*sunPower()*smoothstep(-.15,.22,sun.y);
        return sky+direct*(1.-.79*meadowClouds(p,sun));
    }
    let slope=(meadowLevel(p+vec2f(.37,.24))-meadowLevel(p))/.44;
    let shade=noise2(.11*p+vec2f(13.1-.095*t,3.4));
    return clamp(.88-.89*slope,.48,1.38)*(.43+.68*smoothstep(.21,.65,shade));
}

// 遠くでは草の幅が画素より小さい。日差しと風の向きは手前の葉と揃える。
fn meadowFar(p:vec2f, t:f32, depth:f32)->vec3f {
    let gust=meadowWind(p,t);
    let hue=noise2(p*.22)+.19*noise2(p*1.35);
    let field=mix(vec3f(.035,.155,.025),vec3f(.38,.45,.066),smoothstep(.20,.98,hue));
    let tips=smoothstep(.51,.94,gust)*(.29+.71*noise2(p*vec2f(2.1,5.8)));
    let color=(field+vec3f(.20,.20,.077)*tips)*meadowLight(p,t);
    if(weatherOn()) {
        let sun=meadowSunColor();
        let air=mix(vec3f(.39,.57,.78),vec3f(.87,.45,.27),1.-smoothstep(.04,.48,fieldSun().y));
        let haze=1.-exp(-depth*(.003+.009*humidity()));
        return mix(color*(.08+.94*sun),air*(.05+.80*sun),haze);
    }
    return mix(color,vec3f(.42,.65,.76),1.-exp(-depth*.007));
}

// 同じ根を風で動かさないよう、地面からの高さの二乗に応じて葉を曲げる。
fn meadowBlade(p:vec2f, y:f32, t:f32, depth:f32, row:f32)->vec4f {
    let gust=meadowWind(p,t);
    let drift=noise2(p*.61);
    var reach=.65+.31*drift;
    var press=0.;
    var bend=0.;
    if(weatherOn()) {
        let zone=contactZone();
        let delta=p-zone.xy;
        if(zone.z>.0001) {
            press=(1.-smoothstep(.05,1.,length(delta)/zone.z))*saturate(zone.w);
            bend=press*.53*clamp(delta.x/(.35*zone.z),-1.,1.);
        }
        reach*=1.-.59*press-.12*gust*abs(fieldWind().y)/max(1.,length(fieldWind()));
    }
    let h=clamp(y/reach,0.,1.3);
    let r=hash21(vec2f(row,6.5));
    var sway=.34*gust+.37*(r-.53)+.046*sin(9.*h+row+4.1*t);
    if(weatherOn()) {
        let wind=fieldWind();
        let speed=length(wind);
        let direction=wind/max(.01,speed);
        let flutter=.053*gust*sin(9.*h+row+4.1*t);
        sway=(.31+.14*smoothstep(4.,12.,speed))*gust*direction.x+.37*(r-.53)+flutter+bend;
    }
    let span=.040*max(1.,depth*.22);
    let x=(p.x-sway*h*h-.13*h*(r-.5))/span+12.3*r;
    let seed=vec2f(floor(x),row);
    let id=hash21(seed);
    let pigment=hash21(seed+vec2f(13.4,1.9));
    let lengthScale=.61+.49*id;
    let u=h/lengthScale;
    let flowering=step(.865,pigment)*smoothstep(.77,.82,u);
    let head=flowering*sqrt(max(0.,1.-pow(abs((u-.90)*9.),2.)));
    let spine=.5+.34*(pigment-.5)+.34*(id-.5)*h;
    let thickness=mix(.165,.022,clamp(u*u,0.,1.))+.12*head;
    var pixel=clamp(depth*.0008/span,.004,.35);
    if(weatherOn()) {
        pixel=clamp(depth*.60/(span*f32(textureDimensions(previous).y)),.004,.46);
    }
    let delta=abs(fract(x)-spine);
    let edge=1.-smoothstep(thickness-pixel,thickness+pixel,delta);
    let coverage=edge*(1.-smoothstep(.968,1.013,u));
    if(weatherOn() && h>=.23 && coverage<=0.) {return vec4f(0.);}
    let green=mix(vec3f(.041,.151,.015),vec3f(.36,.49,.055),clamp(.58*drift+.56*pigment,0.,1.));
    let transmission=.30+.87*smoothstep(.14,.92,u)+.29*gust;
    let highlight=vec3f(.38,.34,.117)*pow(gust,3.)*smoothstep(.51,.96,u);
    let blade=green*transmission+highlight+vec3f(.098,.16,.08)*smoothstep(.48,.92,r);
    let grain=vec3f(.94,.70,.245)*(.65+.48*id);
    let ambient=.115+.98*smoothstep(.0,.8,h);
    var color=mix(blade,grain,flowering)*ambient*meadowLight(p,t);
    if(weatherOn()) {
        let dryness=smoothstep(18.,38.,airC())*(1.-humidity());
        color*=(.09+.91*meadowSunColor())*mix(vec3f(1.),vec3f(1.55,.92,.84),dryness)*(1.-.43*press);
    }
    return vec4f(color,max(coverage,1.-smoothstep(.085,.23,h)));
}

fn film(uv:vec2f, t:f32)->vec3f {
    var cameraTime=t;
    var aspect=1.7777778;
    let fastGrass=weatherOn() && fastMode();
    if(weatherOn()) {
        cameraTime=2.+2.9*sin((t-2.)/2.9);
        aspect=fieldAspect();
    }
    let origin=vec3f(.24*cameraTime,1.55+.023*sin(t*1.2),.35*cameraTime);
    let front=normalize(vec3f(-.052+.017*cameraTime,-.106+.012*sin(.84*t),1.));
    let right=normalize(cross(vec3f(0.,1.,0.),front));
    let screen=(vec2f(uv.x,1.-uv.y)-.5)*vec2f(aspect,1.);
    let rd=normalize(1.04*front+screen.x*right+screen.y*cross(front,right));
    let ray=rd/rd.z;
    var tr=1.;
    var color=vec3f(0.);
    // 視線と交差する面をワールド空間に固定すると、前進しても層の順序が変わらない。
    var z=.85;
    var layer=0.;
    for(var j=0;j<102;j++) {
        let dz=z*select(.032,.065024,fastGrass);
        let depth=z-origin.z;
        if(z>20. || tr<.008 || (fastGrass && depth>11.)) {break;}
        let point=origin+depth*ray;
        let y=point.y-meadowLevel(point.xz);
        if(y>1.09+dz*6.) {
            z*=1.13427612;
            layer+=4.;
            continue;
        }
        if(depth>.04 && y<1.09) {
            let grass=meadowBlade(point.xz,y,t,depth,layer);
            var cover=grass.a*(1.-smoothstep(8.,18.,depth));
            if(fastGrass) {cover=grass.a*(1.-smoothstep(5.,11.,depth));}
            color+=tr*cover*grass.rgb;
            tr*=1.-cover;
        }
        layer+=select(1.,2.,fastGrass);
        z+=dz;
    }
    if(tr>.007) {
        var base=meadowSky(rd,t);
        var depth=5.;
        for(var n=0;n<60;n++) {
            let world=origin+ray*depth;
            let gap=world.y-meadowLevel(world.xz)-.48;
            if(gap<.01) {
                base=meadowFar(world.xz,t,depth);
                break;
            }
            if(depth>119.) {break;}
            depth+=max(.065,min(.75*gap,4.6));
        }
        color+=tr*base;
    }
    color*=1.10-.49*dot(uv-.5,uv-.5);
    color*=vec3f(1.08,1.,.956);
    return pow(clamp(color,vec3f(0.),vec3f(1.)),vec3f(.454545));
}

fn landSky(rd:vec3f,t:f32)->vec3f {return polySky(rd,t);}
