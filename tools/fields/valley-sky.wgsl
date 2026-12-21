fn film(uv:vec2f,t:f32)->vec3f {
    let rd=normalize(vec3f((uv.x-.5)*fieldAspect(),(.99-uv.y)*.95,1.18));
    return cloudSky(vec3f(1.35,.34,-.76),rd,uv,t);
}

fn polyValleySky(uv:vec2f,t:f32)->vec3f {
    let rd=normalize(vec3f((uv.x-.5)*fieldAspect(),(.99-uv.y)*.95,1.18));
    return polySky(rd,t);
}
