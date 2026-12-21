fn sampleFlow(p: vec2f, limit: vec2i) -> vec4f {
    let i = vec2i(floor(p));
    let f = fract(p);
    return mix(mix(readCell(i,limit),readCell(i+vec2i(1,0),limit),f.x),
               mix(readCell(i+vec2i(0,1),limit),readCell(i+vec2i(1,1),limit),f.x),f.y);
}
