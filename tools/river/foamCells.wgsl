// Irregular centimetre-sized pockets in the foam. Stretch in the direction of the jet.
fn cells(q:vec2f)->vec2f {
    let uv=floor(q);
    let f=fract(q);
    var best=vec2f(5.);
    for(var j=-1;j<=1;j++){
        for(var i=-1;i<=1;i++){
            let off=vec2f(f32(i),f32(j));
            var n=fract((uv+off).xyx*vec3f(.1031,.11369,.13787));
            n+=vec3f(dot(n,n.yzx+19.19));
            let center=off+.13+.74*fract((n.xx+n.yz)*n.zy);
            let dist=dot(center-f,center-f);
            best=vec2f(min(best.x,dist),min(best.y,max(best.x,dist)));
        }
    }
    return sqrt(best);
}
