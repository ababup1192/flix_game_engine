pub mod Render3d.VolumeShaders {
    pub def upsampleGlsl(): String =
        "#version 330 core\n" +
        "uniform sampler2D image, opaqueDepth;\n" +
        "uniform vec2 origin, clip;\n" +
        "out vec4 fragColor;\n" +
        "float eyeDepth(ivec2 p) {\n" +
        "    float d = texelFetch(opaqueDepth, p, 0).r;\n" +
        "    return clip.x * clip.y / mix(clip.y, clip.x, d);\n" +
        "}\n" +
        "void main() {\n" +
        "    ivec2 small = textureSize(image, 0), fullSize = textureSize(opaqueDepth, 0);\n" +
        "    vec2 pixel = gl_FragCoord.xy - origin;\n" +
        "    vec2 pos = pixel * vec2(small) / vec2(fullSize) - 0.5;\n" +
        "    ivec2 base = ivec2(floor(pos));\n" +
        "    vec2 blend = fract(pos);\n" +
        "    float current = eyeDepth(ivec2(pixel));\n" +
        "    float tolerance = max(0.001, current * 0.005);\n" +
        "    vec4 value = vec4(0.0), fallback = vec4(0.0);\n" +
        "    float total = 0.0, closest = -1.0;\n" +
        "    for(int y = 0; y < 2; ++y) for(int x = 0; x < 2; ++x) {\n" +
        "        ivec2 p = clamp(base + ivec2(x,y), ivec2(0), small - 1);\n" +
        "        ivec2 original = ivec2((vec2(p) + 0.5) * vec2(fullSize) / vec2(small));\n" +
        "        float z = eyeDepth(original);\n" +
        "        vec4 color = texelFetch(image, p, 0);\n" +
        "        if(z <= current && z > closest) { closest = z; fallback = color; }\n" +
        "        float weight = (x == 0 ? 1.0 - blend.x : blend.x) * (y == 0 ? 1.0 - blend.y : blend.y);\n" +
        "        if(abs(current - z) <= tolerance) { value += color * weight; total += weight; }\n" +
        "    }\n" +
        "    fragColor = total > 0.0 ? value / total : fallback;\n" +
        "}\n"

    pub def volumeGlsl(source: String): String =
        "#version 330 core\n" +
        "uniform vec4 fgeViewport;\n" +
        "uniform vec3 fgeEye, fgeRay, fgeRight, fgeUp, fgeLow, fgeHigh, fgeTint, fgeParams;\n" +
        "uniform vec2 fgeClip;\n" +
        "uniform mat4 fgeInverse;\n" +
        "uniform sampler2D fgeDepth;\n" +
        "uniform int fgeSteps;\n" +
        "out vec4 fragColor;\n" +
        "vec4 sampleVolume(vec3 position, float time, float emission, float ds);\n" +
        "bool fgeSlab(float p, float dir, float low, float high, inout float start, inout float stop) {\n" +
        "    if (abs(dir) < 1e-9) return p >= low && p <= high;\n" +
        "    vec2 t = (vec2(low, high) - p) / dir;\n" +
        "    start = max(start, min(t.x,t.y));\n" +
        "    stop = min(stop, max(t.x,t.y));\n" +
        "    return start < stop;\n" +
        "}\n" +
        "void main() {\n" +
        "    vec2 pixel = gl_FragCoord.xy - fgeViewport.xy;\n" +
        "    vec2 fullSize = vec2(textureSize(fgeDepth, 0));\n" +
        "    if (any(notEqual(fullSize, fgeViewport.zw))) pixel = floor(pixel * fullSize / fgeViewport.zw) + 0.5;\n" +
        "    vec2 ndc = 2.0 * pixel / fullSize - 1.0;\n" +
        "    vec3 direction = fgeRay + ndc.x * fgeRight + ndc.y * fgeUp;\n" +
        "    float stretch = length(direction);\n" +
        "    float depth = texelFetch(fgeDepth, ivec2(pixel), 0).r;\n" +
        "    float nearZ = fgeClip.x, farZ = fgeClip.y;\n" +
        "    float start = nearZ * stretch;\n" +
        "    float stop = (nearZ * farZ / mix(farZ, nearZ, depth)) * stretch;\n" +
        "    vec3 origin = (fgeInverse * vec4(fgeEye, 1)).xyz;\n" +
        "    vec3 ray = mat3(fgeInverse) * (direction / stretch);\n" +
        "    for (int axis = 0; axis < 3; ++axis)\n" +
        "        if (!fgeSlab(origin[axis],ray[axis],fgeLow[axis],fgeHigh[axis],start,stop)) discard;\n" +
        "    float stepLen = (stop-start) / float(fgeSteps);\n" +
        "    float ds = stepLen * fgeParams.z;\n" +
        "    float trans = 1.0;\n" +
        "    vec3 light = vec3(0);\n" +
        "    for (int i = 0; i < fgeSteps; ++i) {\n" +
        "        vec3 p = origin + ray * (start + (float(i) + 0.5) * stepLen);\n" +
        "        vec4 s = sampleVolume(p,fgeParams.x,fgeParams.y,ds);\n" +
        "        if (any(isnan(s)) || any(isinf(s))) continue;\n" +
        "        float alpha = 1.0 - exp(-max(s.a,0.0) * ds);\n" +
        "        light += trans * alpha * s.rgb;\n" +
        "        trans *= 1.0-alpha;\n" +
        "        if (trans < 0.012) break;\n" +
        "    }\n" +
        "    fragColor = vec4(light * fgeTint, 1.0-trans);\n" +
        "}\n" +
        source

    pub def volumeWgsl(source: String, msaa: Bool): String =
        let depth = if (msaa) "texture_depth_multisampled_2d" else "texture_depth_2d";
        Texture3d.srgbToLinearWgsl("fgeVolumeLinear") + Texture3d.linearToSrgbWgsl("fgeVolumeSrgb") +
        "@group(0) @binding(1) var fgeVolumeDepth: " + depth + ";\n" +
        "struct FgeVolumeValues {\n" +
        "    inverseWorld: mat4x4f,\n" +
        "    eyeNear: vec4f, rayFar: vec4f, rightTime: vec4f, upEmission: vec4f,\n" +
        "    lowDensity: vec4f, highSteps: vec4f, tint: vec3f, seed: u32,\n" +
        "    viewport: vec4f, params0: vec4f, params1: vec4f, pixelScale: vec4f\n" +
        "}\n" +
        "@group(0) @binding(0) var<uniform> fgeVolume: FgeVolumeValues;\n" +
        "fn volumeSeed()->u32 {return fgeVolume.seed;}\n" +
        "fn volumeParams0()->vec4f {return fgeVolume.params0;}\n" +
        "fn volumeParams1()->vec4f {return fgeVolume.params1;}\n" +
        "@fragment fn fs_main(@builtin(position) pos:vec4f)->@location(0) vec4f {\n" +
        "    let v=fgeVolume;\n" +
        "    let pixel=floor(pos.xy*v.pixelScale.xy+v.pixelScale.zw)+vec2f(.5);\n" +
        "    let ndc=(pixel-v.viewport.xy)/v.viewport.zw*vec2f(2,-2)+vec2f(-1,1);\n" +
        "    let ray=v.rayFar.xyz+ndc.x*v.rightTime.xyz+ndc.y*v.upEmission.xyz;\n" +
        "    let stretch=length(ray);\n" +
        "    let z=textureLoad(fgeVolumeDepth,vec2i(pixel),0);\n" +
        "    let origin=(v.inverseWorld*vec4f(v.eyeNear.xyz,1)).xyz;\n" +
        "    let direction=(v.inverseWorld*vec4f(ray/stretch,0)).xyz;\n" +
        "    var start=v.eyeNear.w*stretch;\n" +
        "    var stop=(v.eyeNear.w*v.rayFar.w/mix(v.rayFar.w,v.eyeNear.w,z))*stretch;\n" +
        "    for(var i=0;i<3;i++) {\n" +
        "        if(abs(direction[i])<1e-9) {\n" +
        "            if(origin[i]<v.lowDensity[i] || origin[i]>v.highSteps[i]){discard;}\n" +
        "        } else {\n" +
        "            let slab=(vec2f(v.lowDensity[i],v.highSteps[i])-origin[i])/direction[i];\n" +
        "            start=max(start,min(slab.x,slab.y));\n" +
        "            stop=min(stop,max(slab.x,slab.y));\n" +
        "        }\n" +
        "    }\n" +
        "    if(stop<=start){discard;}\n" +
        "    let count=i32(v.highSteps.w);\n" +
        "    let stepLen=(stop-start)/f32(count);\n" +
        "    let ds=stepLen*v.lowDensity.w;\n" +
        "    var trans=1.;\n" +
        "    var color=vec3f(0);\n" +
        "    for(var i=0;i<count;i++){\n" +
        "        let local=origin+direction*(start+(f32(i)+.5)*stepLen);\n" +
        "        let s=sampleVolume(local,v.rightTime.w,v.upEmission.w,ds);\n" +
        "        if(!all(abs(s)<=vec4f(3.4e38))){continue;}\n" +
        "        let alpha=1.-exp(-max(0.,s.a)*ds);\n" +
        "        color+=trans*alpha*max(s.rgb,vec3f(0));\n" +
        "        trans*=1.-alpha;\n" +
        "        if(trans<.009){break;}\n" +
        "    }\n" +
        "    let opacity=1.-trans;\n" +
        "    if(opacity<=0.){return vec4f(0); }\n" +
        "    let straight=color*vec3f(fgeVolumeLinear(v.tint.r),fgeVolumeLinear(v.tint.g),fgeVolumeLinear(v.tint.b))/opacity;\n" +
        "    return vec4f(vec3f(fgeVolumeSrgb(straight.r),fgeVolumeSrgb(straight.g),fgeVolumeSrgb(straight.b))*opacity,opacity);\n" +
        "}\n" +
        source

    pub def upsampleWgsl(ms: Bool): String =
        let depth = if (ms) "texture_depth_multisampled_2d" else "texture_depth_2d";
        "@group(0) @binding(2) var depth:" + depth + ";\n" +
        "struct Upsample { viewport:vec4f, clip:vec4f }\n" +
        "@group(0) @binding(0) var<uniform> u:Upsample;\n" +
        "@group(0) @binding(1) var image:texture_2d<f32>;\n" +
        "fn eyeDepth(pixel:vec2i)->f32 {\n" +
        "    let z=textureLoad(depth,pixel,0);\n" +
        "    return u.clip.x*u.clip.y/mix(u.clip.y,u.clip.x,z);\n" +
        "}\n" +
        "@fragment fn fs_main(@builtin(position) pos:vec4f)->@location(0) vec4f {\n" +
        "    let size=vec2i(textureDimensions(image));\n" +
        "    let cell=(pos.xy-u.viewport.xy)*vec2f(size)/u.viewport.zw-.5;\n" +
        "    let base=vec2i(floor(cell));\n" +
        "    let blend=fract(cell);\n" +
        "    let current=eyeDepth(vec2i(pos.xy));\n" +
        "    let tolerance=max(.001,current*.005);\n" +
        "    var sum=vec4f(0);\n" +
        "    var weight=0.;\n" +
        "    var closest=-1.;\n" +
        "    var fallback=vec4f(0);\n" +
        "    for(var y=0;y<2;y++){for(var x=0;x<2;x++){\n" +
        "        let p=clamp(base+vec2i(x,y),vec2i(0),size-1);\n" +
        "        let samplePixel=vec2i((vec2f(p)+.5)*(u.viewport.zw/vec2f(size))+u.viewport.xy);\n" +
        "        let z=eyeDepth(samplePixel);\n" +
        "        let color=textureLoad(image,p,0);\n" +
        "        if(z<=current && z>closest){closest=z;fallback=color;}\n" +
        "        let factors=select(vec2f(1)-blend,blend,vec2i(x,y)==vec2i(1));\n" +
        "        if(abs(current-z)<=tolerance){let w=factors.x*factors.y;sum+=color*w;weight+=w;}\n" +
        "    }}\n" +
        "    if(weight>0.){return sum/weight;}\n" +
        "    return fallback;\n" +
        "}\n"
}
