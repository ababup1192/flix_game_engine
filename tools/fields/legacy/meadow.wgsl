// Leeward folds in the foreground are short. Distant hills rise above them.
fn meadowLevel(p:vec2f)->f32 {
    let low=1.38*sin(dot(p,vec2f(.118,.09))-1.2)
        +.75*sin(dot(p,vec2f(-.101,.165))+1.26)
        +.36*sin(dot(p,vec2f(.180,.135))+.23)-.045*p.y+.49;
    let high=3.6+3.2*sin(dot(p,vec2f(.067,.026))-1.57)
        +1.60*sin(dot(p,vec2f(.08,-.062)))+.49*sin(dot(p,vec2f(-.122,.126)));
    return mix(low,high,smoothstep(24.,58.,p.y));
}

fn meadowSky(rd:vec3f, t:f32)->vec3f {
    let y=max(rd.y,0.);
    let sun=normalize(vec3f(.95,.57,.72));
    let glare=pow(max(dot(rd,sun),0.),12.);
    let blue=mix(vec3f(.70,.88,.98),vec3f(.046,.30,.63),smoothstep(.015,.43,y));
    var color=blue+vec3f(.72,.53,.33)*glare;
    let q=rd.xz/(y+.045)*vec2f(1.13,.84)-vec2f(.022*t,7.2);
    var clouds=.52*noise2(q)+.26*noise2(2.3*q)+.13*noise2(5.2*q)+.09*noise2(14.1*q);
    clouds+=.05*(noise2(q*31.)-.5);
    let cloudColor=mix(vec3f(.67,.75,.85),vec3f(1.18,1.15,1.07),smoothstep(.48,.75,clouds));
    color=mix(color,cloudColor,smoothstep(.49,.64,clouds)*smoothstep(.055,.19,y));
    let a=rd.x/rd.z;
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
        let mountain=mix(shade,vec3f(.59,.78,.88),air)+glare*.30;
        color=mix(color,mountain,1.-smoothstep(-.001,.001,rd.y-ridge));
    }
    return color;
}

fn meadowWind(p:vec2f, t:f32)->f32 {
    let gust=1.51*p.x+.73*p.y-4.2*t+3.2*noise2(.39*p-.36*t);
    return .50+.33*sin(gust)+.17*sin(.53*gust-.64*p.y+1.9*t);
}

fn meadowLight(p:vec2f,t:f32)->f32 {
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
    return mix(color,vec3f(.42,.65,.76),1.-exp(-depth*.007));
}

// 同じ根を風で動かさないよう、地面からの高さの二乗に応じて葉を曲げる。
fn meadowBlade(p:vec2f, y:f32, t:f32, depth:f32, row:f32)->vec4f {
    let gust=meadowWind(p,t);
    let drift=noise2(p*.61);
    let reach=.65+.31*drift;
    let h=clamp(y/reach,0.,1.3);
    let r=hash21(vec2f(row,6.5));
    let sway=.34*gust+.37*(r-.53)+.046*sin(9.*h+row+4.1*t);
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
    let pixel=clamp(depth*.0008/span,.004,.35);
    let delta=abs(fract(x)-spine);
    let edge=1.-smoothstep(thickness-pixel,thickness+pixel,delta);
    let coverage=edge*(1.-smoothstep(.968,1.013,u));
    let green=mix(vec3f(.041,.151,.015),vec3f(.36,.49,.055),clamp(.58*drift+.56*pigment,0.,1.));
    let transmission=.30+.87*smoothstep(.14,.92,u)+.29*gust;
    let highlight=vec3f(.38,.34,.117)*pow(gust,3.)*smoothstep(.51,.96,u);
    let blade=green*transmission+highlight+vec3f(.098,.16,.08)*smoothstep(.48,.92,r);
    let grain=vec3f(.94,.70,.245)*(.65+.48*id);
    let ambient=.115+.98*smoothstep(.0,.8,h);
    let color=mix(blade,grain,flowering)*ambient*meadowLight(p,t);
    return vec4f(color,max(coverage,1.-smoothstep(.085,.23,h)));
}

fn film(uv:vec2f, t:f32)->vec3f {
    let origin=vec3f(.24*t,1.55+.023*sin(t*1.2),.35*t);
    let front=normalize(vec3f(-.052+.017*t,-.106+.012*sin(.84*t),1.));
    let right=normalize(cross(vec3f(0.,1.,0.),front));
    let screen=(vec2f(uv.x,1.-uv.y)-.5)*vec2f(1.7777778,1.);
    let rd=normalize(1.04*front+screen.x*right+screen.y*cross(front,right));
    let ray=rd/rd.z;
    var tr=1.;
    var color=vec3f(0.);
    // 視線と交差する面をワールド空間に固定すると、前進しても層の順序が変わらない。
    var z=.85;
    var layer=0.;
    for(var j=0;j<102;j++) {
        let dz=z*.032;
        let depth=z-origin.z;
        if(z>20. || tr<.008) {break;}
        let point=origin+depth*ray;
        let y=point.y-meadowLevel(point.xz);
        if(y>1.09+dz*6.) {
            z*=1.13427612;
            layer+=4.;
            continue;
        }
        if(depth>.04 && y<1.09) {
            let grass=meadowBlade(point.xz,y,t,depth,layer);
            let cover=grass.a*(1.-smoothstep(8.,18.,depth));
            color+=tr*cover*grass.rgb;
            tr*=1.-cover;
        }
        layer+=1.;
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
