@group(0) @binding(0) var previous: texture_2d<f32>;
@group(0) @binding(1) var updated: texture_storage_2d<rgba16float, write>;
@group(0) @binding(2) var<uniform> params: vec4f;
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
