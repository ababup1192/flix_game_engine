// 高速モードでは格子の左上 1/4 に空を保持。前フレームの強い光を長く残さないように差を制限する。
fn cacheCloud(id:vec2u,size:vec2u) {
    let halfSize=(size+vec2u(1u))/2u;
    if(any(id>=halfSize)){return;}
    let t=frame.clock.x;
    let p=vec2i(id);
    let jitter=.27*vec2f(sin(t*175.),cos(t*209.));
    let uv=fieldUv((vec2f(id)+.5+jitter)/vec2f(halfSize));
    var c=film(uv,t);
    let old=textureLoad(previous,p,0);
    let stamp=2.+frame.display.y;
    if(t>0. && old.w==stamp) {
        let limit=.055+.11*c;
        c=mix(c,clamp(old.rgb,c-limit,c+limit),.42);
    }
    textureStore(updated,p,vec4f(c,stamp));
}
