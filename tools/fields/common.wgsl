@group(0) @binding(0) var previous: texture_2d<f32>;
@group(0) @binding(1) var updated: texture_storage_2d<rgba16float, write>;
struct FieldFrame {
    clock: vec4f,
    display: vec4f,
    wind: vec4f,
    sun: vec4f,
    air: vec4f,
    contact: vec4f,
    material: vec4f,
}
@group(0) @binding(2) var<uniform> frame: FieldFrame;

fn weatherOn()->bool {return frame.display.x==1.;}
fn faceted()->bool {return weatherOn() && frame.display.y==4.;}
fn fastMode()->bool {return weatherOn() && frame.display.z==1.;}
fn fieldWind()->vec2f {return select(vec2f(3.,.5),frame.wind.xy,weatherOn());}
fn windTravel()->vec2f {return select(fieldWind()*frame.clock.x,frame.wind.zw,weatherOn());}
fn fieldSun()->vec3f {
    let v=select(vec3f(.36,.12,.925),frame.sun.xyz,weatherOn());
    return select(vec3f(0.,1.,0.),v*inverseSqrt(max(dot(v,v),1e-8)),dot(v,v)>1e-8);
}
fn sunPower()->f32 {return select(1.,clamp(frame.sun.w,0.,2.),weatherOn());}
fn cloudCover()->f32 {return saturate(frame.air.x);}
fn humidity()->f32 {return saturate(frame.air.y);}
fn airC()->f32 {return clamp(frame.air.z,-80.,80.);}
fn contactZone()->vec4f {return frame.contact;}
fn magmaHeat()->f32 {return select(1.,saturate(frame.material.x),weatherOn());}
fn viscosity()->f32 {return saturate(frame.material.y);}
fn glassIOR()->f32 {return select(1.52,clamp(frame.material.z,1.,2.4),weatherOn());}
fn dispersion()->f32 {return clamp(frame.material.w,0.,.08);}
fn surfaceHeat()->f32 {
    let chill=.08*humidity()+.035*min(length(fieldWind())*.2,1.)+.035*clamp((22.-airC())/40.,-1.,1.);
    return saturate(magmaHeat()*(1.-chill));
}
fn fieldAspect()->f32 {
    let size=textureDimensions(previous);
    return f32(size.x)/f32(size.y);
}
fn fieldGust(p:vec2f)->f32 {
    let q=p-windTravel();
    return saturate(length(fieldWind())*.17)*(.36+.64*noise2(q*.21));
}
fn fieldUv(uv:vec2f)->vec2f {
    if(!weatherOn()){return uv;}
    let style=frame.display.y;
    if(style==5.){
        let steps=round(180.*vec2f(fieldAspect(),1.));
        return (floor(uv*steps)+.5)/steps;
    }
    return uv;
}
fn fieldDisplay(rgb:vec3f)->vec3f {
    if(!weatherOn()){return rgb;}
    let s=frame.display.y;
    let c=saturate(rgb*max(0.,frame.display.w));
    let y=dot(c,vec3f(.2126,.7152,.0722));
    if(s==1.){return saturate((c-.43)*1.12+.43+mix(vec3f(.00,.037,.065),vec3f(.092,.024,-.043),y));}
    if(s==2.){
        let band=round(6.*y)/6.;
        return saturate(mix(vec3f(y),c,1.28)+.69*(band-y)+vec3f(.029,.025,.07));
    }
    if(s==3.){return saturate(mix(vec3f(y),c,1.45)*.87+vec3f(.073,.021,.102));}
    if(s==5.){return round(c*vec3f(7.,9.,7.))/vec3f(7.,9.,7.);}
    return c;
}
fn hash21(p:vec2f)->f32 {
    var q=fract(vec3f(p.xyx)*vec3f(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
fn hash4(n:vec4u)->vec4f {
    var a=n*747796405u+2891336453u;
    a=((a>>((a>>vec4u(28u))+4u))^a)*277803737u;
    return vec4f((a>>vec4u(22u))^a)*(1./4294967296.);
}
fn lattice(p:vec3f)->vec4f {
    let q=bitcast<vec3u>(vec3i(p));
    return hash4(vec4u(q.x+317u*q.y+15731u*q.z)+vec4u(0u,1u,317u,318u));
}
fn noise2(p:vec2f)->f32 {
    let a=lattice(vec3f(floor(p),0.));
    let d=fract(p);
    let u=d*d*(3.-2.*d);
    return mix(mix(a.x,a.y,u.x),mix(a.z,a.w,u.x),u.y);
}
fn noise3(p:vec3f)->f32 {
    let q=floor(p);
    let d=fract(p);
    let u=d*d*(3.-2.*d);
    let a=mix(lattice(q),lattice(q+vec3f(0.,0.,1.)),u.z);
    return mix(mix(a.x,a.y,u.x),mix(a.z,a.w,u.x),u.y);
}
fn turn(theta:f32)->mat2x2f {
    return mat2x2f(cos(theta),sin(theta),-sin(theta),cos(theta));
}
