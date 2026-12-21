// 空の輪郭を画面の解像度に依存させない。積雲の各房は対向する 10 組の平面で囲む。
const cloudPlanes=array<vec3f,10>(
    vec3f(1.,1.,1.),vec3f(-1.,1.,1.),vec3f(1.,-1.,1.),vec3f(-1.,-1.,1.),
    vec3f(0.,.618034,1.618034),vec3f(0.,-.618034,1.618034),
    vec3f(.618034,1.618034,0.),vec3f(-.618034,1.618034,0.),
    vec3f(1.618034,0.,.618034),vec3f(-1.618034,0.,.618034)
);

// 座標は各雲の中心までの奥行きを 1 とする。房ごとの回転は縦長の同じ面が並ぶのを防ぐ。
fn polyPuff(ray:vec3f,center:vec2f,radii:vec2f,angle:f32)->vec4f {
    let depth=min(.12,radii.y*1.32);
    if(any(abs(ray.xy-center)>radii*1.2+depth*abs(ray.xy))){return vec4f(0.,0.,0.,2.);}
    let stretch=vec3f(radii,depth);
    let rot=turn(angle);
    let p=vec3f(-center,-1.)/stretch;
    let v=ray/stretch;
    let ro=vec3f(rot*p.xy,p.z);
    let rd=vec3f(rot*v.xy,v.z);
    var entry=0.;
    var exit=2.;
    var face=vec3f(0.,1.,0.);
    for(var i=0;i<10;i++){
        let n=cloudPlanes[i];
        let slope=dot(rd,n);
        let d=dot(ro,n);
        let side=select(-1.,1.,slope<0.);
        let inv=1./max(abs(slope),.000001);
        let a=(side*d-1.376382)*inv;
        let b=(side*d+1.376382)*inv;
        if(a>entry){entry=a;face=n*side;}
        exit=min(exit,b);
    }
    if(entry>=exit){return vec4f(0.,0.,0.,2.);}
    let normal=normalize(vec3f(transpose(rot)*face.xy,face.z)/stretch);
    return vec4f(normal,entry);
}

fn polyCloudLight(face:vec3f,ray:vec3f,sun:vec3f)->vec3f {
    let warm=saturate(1.-1.8*sun.y);
    let edge=1.-saturate(-dot(face,normalize(ray)));
    let bounce=saturate(.47+.56*face.y+.52*dot(face.xz,sun.xz-ray.xz));
    let haze=.08+.21*humidity();
    let shade=mix(vec3f(.21,.27,.49),vec3f(.32,.165,.345),warm);
    let middle=mix(vec3f(.63,.75,.97),vec3f(1.02,.49,.36),warm);
    let cream=mix(vec3f(1.46,1.38,1.27),vec3f(1.75,1.04,.60),warm);
    let c=mix(mix(shade,middle,smoothstep(.08,.77,bounce)),cream,smoothstep(.55,1.,bounce));
    let rim=pow(edge,2.)*(.29+1.36*exp(-length(normalize(ray)-sun)*4.));
    return (c+cream*(rim+haze*.19))*(.085+.96*sunPower());
}

fn polySky(rd:vec3f,t:f32)->vec3f {
    let sun=fieldSun();
    let light=sunPower()*smoothstep(-.09,.1,sun.y);
    let angle=length(rd-sun);
    let noon=smoothstep(.04,.55,sun.y);
    let high=mix(vec3f(.048,.166,.47),vec3f(.036,.30,.76),noon);
    let horizon=mix(vec3f(1.34,.49,.24),vec3f(.87,.91,1.1),noon);
    let mist=mix(vec3f(.41,.209,.447),vec3f(.18,.45,.88),noon);
    let h=max(0.,rd.y);
    var sky=mix(horizon,mist,smoothstep(.015,.235,h));
    sky=mix(sky,high,smoothstep(.14,.438,h));
    sky*=.055+.96*light;
    let glow=mix(vec3f(1.,.49,.16),vec3f(1.,.83,.59),noon)*light;
    sky+=glow*(.94*exp(-angle*5.)+1.74*exp(-angle*19.));
    let drift=windTravel()*.0018;
    let ray=rd/max(.20,abs(rd.z));
    let cover=cloudCover();
    if(rd.z>.20 && ray.y>-.09 && ray.y<.59 && cover>.0){
        let spread=.71+.66*cover;
        var nearest=vec4f(0.,0.,0.,2.);
        for(var i=0;i<14;i++){
            let j=i%7;
            let right=i>=7;
            let side=select(-1.,1.,right);
            let f=f32(i);
            let r=hash21(vec2f(f,71.));
            let bank=select(.195,.126,right);
            let x=side*(.245+.112*f32(j))+.04*(r-.5);
            let swell=select(.0,.043,j>=2 && j<=4);
            let y=bank+swell+.024*r+.006*sin(.44*t+f);
            let w=.11+.093*r;
            let a=.018+.058*r+swell;
            let center=vec2f(2.6*fract((x+drift.x)/2.6+.5)-1.3,y+.024*sin(8.75*drift.y));
            let hit=polyPuff(ray,center,spread*vec2f(w,a),r*2.5);
            if(hit.w<nearest.w){nearest=hit;}
        }
        if(nearest.w<2.){
            let c=polyCloudLight(nearest.xyz,ray,sun);
            let alpha=smoothstep(.0,.16,cover)*smoothstep(.036,.17,angle);
            sky=mix(sky,c,alpha*.86);
        }
    }
    let disk=1.-smoothstep(.024,.0255,angle);
    return sky+glow*(.85*exp(-64.*abs(angle-.024)))+vec3f(8.,6.3,3.6)*light*disk;
}

fn polySkyFilm(uv:vec2f,t:f32)->vec3f {
    let screen=vec2f((uv.x-.5)*fieldAspect(),.355-uv.y);
    let ray=vec3f(screen/1.14,1.);
    let rd=normalize(ray);
    let sun=fieldSun();
    let sky=polySky(rd,t);
    let cover=cloudCover();
    let travel=windTravel();
    let power=.085+.96*sunPower();
    var c=mix(vec3f(.17,.13,.35)*power,sky,smoothstep(-.19,.008,rd.y));
    let light=vec3f(1.17,.52,.19)*exp(-length(rd-sun)*3.)*sunPower();
    if(ray.y<.14 && cover>.0){
        for(var i=0;i<5;i++){
            let row=f32(i);
            let scale=.052*exp2(.83*row);
            let spacing=1.34*scale;
            let offset=(travel.x*.004+.055*sin(.36*t))*scale*3.;
            let id=floor((ray.x-offset)/spacing)+.5;
            var nearest=vec4f(0.,0.,0.,2.);
            for(var j=-1;j<=1;j++){
                let x=id+f32(j);
                let r=hash21(vec2f(x,row+19.));
                let seed=hash21(vec2f(x,row+57.));
                let y=-(1.11+.29*seed+.11*sin(.46*t+row))*scale;
                let center=vec2f(x*spacing+offset,y+.032*sin(.1875*travel.y));
                let radii=vec2f(1.36+.31*seed,.62+.56*r)*scale*(.83+.61*cover);
                let hit=polyPuff(ray,center,radii,seed*3.);
                if(hit.w<nearest.w){nearest=hit;}
            }
            if(nearest.w<2.){
                let face=polyCloudLight(nearest.xyz,ray,sun);
                let haze=.61-.14*row;
                let layer=mix(face,sky+light,haze);
                c=mix(c,layer,smoothstep(.0,.17,cover));
            }
        }
    }
    c*=1.03-.42*dot(uv-.5,uv-.5);
    return pow(saturate(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14)),vec3f(.454545));
}
