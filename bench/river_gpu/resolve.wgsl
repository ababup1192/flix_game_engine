@group(0) @binding(0) var previous: texture_2d<f32>;
@group(0) @binding(1) var updated: texture_storage_2d<rgba16float, write>;
@group(0) @binding(2) var<uniform> params: vec4f;
@group(0) @binding(3) var channel: texture_2d<f32>;
fn columns()->i32 {return select(3,4,textureDimensions(previous).x==2560u);}
fn density()->f32 {return select(32.,64.,textureDimensions(previous).x>=1536u);}
fn cell(p:vec2i)->vec4f {
    return textureLoad(previous,clamp(p,vec2i(0),vec2i(textureDimensions(previous))/vec2i(columns(),1)-1),0);
}
const x = vec2i(1,0);
const z = vec2i(0,1);
fn height(p:vec2i)->f32 {
    let size=vec2i(textureDimensions(previous))/vec2i(columns(),1);
    return textureLoad(previous,clamp(p,vec2i(0),size-1)+vec2i(2*size.x,0),0).r;
}
fn ray(p:vec2i)->vec2f {
    let n = normalize(vec3f(height(p-x)-height(p+x),2./density(),height(p-z)-height(p+z)));
    let d = refract(normalize(vec3f(-0.34,-0.87,-0.93)),n,1./1.333);
    return d.xz / max(-d.y,0.1);
}
// Gather the rays landing in this receiver texel around the flat-water solution.
var<workgroup> slopes: array<vec3f,256>;
fn flux(p:vec2i, local:vec2i, depth:f32, radius:i32)->f32 {
    let incident = normalize(vec3f(-0.34,-0.87,-0.93));
    let flat = refract(incident,vec3f(0.,1.,0.),1./1.333);
    let origin = p-vec2i(round(flat.xz/(-flat.y)*(density()*depth)));
    let start = origin-local-vec2i(4);
    let lane = local.y*8+local.x;
    workgroupBarrier();
    for(var k=lane; k<256; k+=64) {
        let q=start+vec2i(k%16,k/16);
        slopes[k]=vec3f(ray(q),height(q));
    }
    workgroupBarrier();
    var energy = 0.;
    for(var j = -radius; j<=radius; j++){
        for(var i = -radius; i<=radius; i++){
            let q = origin+vec2i(i,j);
            let d=slopes[(local.y+4+j)*16+local.x+4+i];
            let offset = vec2f(q-p)+d.xy*(density()*(depth+d.z));
            let w = max(vec2f(0.),vec2f(1.)-abs(offset));
            energy += w.x*w.y;
        }
    }
    return min(energy,5.);
}
@compute @workgroup_size(8,8)
fn main(@builtin(global_invocation_id) gid:vec3u,@builtin(local_invocation_id) lid:vec3u) {
    let dims=textureDimensions(previous)/vec2u(u32(columns()),1);
    let p = vec2i(gid.xy);
    let local = vec2i(lid.xy);
    let shallow=flux(p,local,.34,2);
    let middle=flux(p,local,select(.62,.79,columns()==4),3);
    let deep=flux(p,local,select(.94,1.25,columns()==4),4);
    if(any(gid.xy >= dims)) {return;}
    if(columns()==4) {
        let env=p+vec2i(3*i32(dims.x),0);
        var e=vec3f(.5);
        if(textureDimensions(channel).x>1u){ e=textureLoad(channel,env,0).rgb; }
        textureStore(updated,env,vec4f(e*e*4.,1.));
    }
    let s = cell(p);
    let aux=p+vec2i(i32(dims.x),0);
    let stream=textureLoad(previous,aux,0);
    textureStore(updated,aux,stream);
    // Retain thin filaments while sharpening the leading edge of dense foam.
    let detail = s.a-0.25*(cell(p+x).a+cell(p-x).a+cell(p+z).a+cell(p-z).a);
    let foam = mix(s.a,smoothstep(0.08,0.64,s.a+detail*2.4),0.72);
    // A uniform incline should not broaden the sun reflection.
    let h = height(p);
    let curvature = vec2f(height(p+x)+height(p-x),height(p+z)+height(p-z))-2.*h;
    let spread = smoothstep(.012,.19,density()*length(curvature));
    var key=1.;
    var sky=1.;
    if(textureDimensions(channel).x>1u){
        let light=textureLoad(channel,aux,0);
        let q=(vec2f(p)+.5)/vec2f(dims);
        let fleck=sin(143.*q.x+39.*q.y+.64*params.x)*cos(91.*q.y-25.*q.x+.47*params.x);
        key=.16+.84*light.r+.14*(1.-light.r)*smoothstep(.35,.93,fleck);
        sky=mix(1.65,.045,smoothstep(.07,.92,light.g*.66+light.b*.34));
    }
    textureStore(updated,aux+vec2i(i32(dims.x),0),vec4f(middle,key,spread,sky));
    textureStore(updated,p,vec4f(height(p),foam,shallow,deep));
}
