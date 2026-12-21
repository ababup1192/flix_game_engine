// Side planes work with both standard and reversed depth. A missing camera
// is zero-filled, so no plane can reject the box.
fn intersectsClipXY(viewProjection:mat4x4f, center:vec3f, extent:vec3f)->bool {
    let rows=transpose(viewProjection);
    for(var i=0u;i<2u;i++){
        let a=rows[3]+rows[i];
        let b=rows[3]-rows[i];
        if(dot(a,vec4f(center,1.))+dot(abs(a.xyz),extent)<0. ||
           dot(b,vec4f(center,1.))+dot(abs(b.xyz),extent)<0.) {return false;}
    }
    return true;
}
