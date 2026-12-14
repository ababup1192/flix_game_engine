struct Cue {
    shape:vec4f, paint:vec4f, light:vec4f, body:vec4f, residue:vec4f,
    element:u32, form:u32, rank:u32, t:f32
}
fn back()->vec3f{return normalize(vec3f(.36,.32,1.));}
fn right()->vec3f{return normalize(cross(vec3f(0,1,0),back()));}
fn up()->vec3f{return cross(back(),right());}
fn sat(x:f32)->f32{return clamp(x,0.,1.);}
fn sq(x:f32)->f32{return x*x;}
fn bell(d:f32,w:f32)->f32{return exp(-sq(d/w));}
fn hash(p:vec3f)->f32{var q=fract(p*vec3f(.1031,.1030,.0973));q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
fn noise(p:vec3f)->f32{
    let i=floor(p);let f=fract(p);let k=f*f*(3.-2.*f);
    let o=vec3f(1,0,0);
    return mix(mix(mix(hash(i),hash(i+o.xyy),k.x),mix(hash(i+o.yxy),hash(i+o.xxy),k.x),k.y),
               mix(mix(hash(i+o.yyx),hash(i+o.xyx),k.x),mix(hash(i+o.yxx),hash(i+1.),k.x),k.y),k.z);
}
fn darkCenter(c:Cue)->vec3f{
    return vec3f(select(0.,-.58+1.20*c.body.y,c.form==1u),.65+.12*c.body.z+.10*sin(c.t*1.4),0.);
}
