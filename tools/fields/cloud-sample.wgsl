fn cloudSample(uv:vec2f)->vec3f {
    var n=textureDimensions(previous);
    if(fastMode() && !faceted()) {n=(n+vec2u(1u))/2u;}
    let at=clamp(uv*vec2f(n)-.5,vec2f(0.),vec2f(n)-1.);
    let a=vec2i(at);
    let b=min(a+1,vec2i(n)-1);
    let w=fract(at);
    let top=mix(textureLoad(previous,a,0),textureLoad(previous,vec2i(b.x,a.y),0),w.x);
    let bottom=mix(textureLoad(previous,vec2i(a.x,b.y),0),textureLoad(previous,b,0),w.x);
    return mix(top,bottom,w.y).rgb;
}
