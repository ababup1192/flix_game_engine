const stones=array<vec4f,9>(
        vec4f(-1.06,.01,3.34,.33),vec4f(-.75,-.014,3.62,.17),vec4f(-1.29,.04,3.06,.18),
        vec4f(-.39,-.04,5.75,.255),vec4f(-.63,.019,5.46,.14),
        vec4f(1.38,.04,5.42,.37),vec4f(1.21,.03,5.11,.19),
        vec4f(.55,-.03,7.6,.24),vec4f(-1.04,.09,8.8,.44));

// Discharge follows the channel towards -Z. The banks and every boulder use
// the same world coordinates as the visible geometry.
struct Reach {
    velocity: vec2f,
    depth: f32,
    lip: f32,
    wake: f32,
    spray: f32,
    shade: f32,
}
fn channelDepth(p:vec2f)->f32 {
    let lateral=abs(p.x-stripCenter(p.y))/stripWidth(p.y);
    let pool=.66+.15*sin(.73*p.y+1.)+.10*noise2(p*1.23);
    return .045+pool*(1.-smoothstep(.18,1.065,lateral));
}
fn currentAt(p:vec2f,t:f32)->Reach {
    let depth=channelDepth(p);
    let width=stripWidth(p.y);
    let u=(p.x-stripCenter(p.y))/width;
    let tangent=stripSlope(p.y);
    let speed=(.77+.69*(1.-smoothstep(.23,1.09,abs(u))))*clamp(1.17/width,.8,1.27);
    let base=speed*normalize(vec2f(-tangent,-1.));
    var v=base;
    var lip=0.;
    var wake=0.;
    var jet=0.;
    var shade=1.;
    for(var j=0;j<9;j++){
        let rock=stones[j];
        let delta=p-rock.xz;
        if(abs(delta.x)>rock.w*3.5 || delta.y>rock.w*2.5 || delta.y< -rock.w*9.){continue;}
        let rel=delta*vec2f(.89,1.)/rock.w;
        let radius=length(rel);
        let normal=rel/max(radius,.001);
        let edge=1.-smoothstep(.84,1.74,radius);
        let approach=max(0.,-dot(normal,base));
        let upstream=smoothstep(-.6,.52,rel.y);
        let shoulder=abs(normal.x)*edge;
        // Cancel the normal velocity at the boundary and accelerate around the shoulders.
        v-=normal*dot(v,normal)*(1.-smoothstep(.93,2.44,radius));
        v+=vec2f(normal.x*.78*upstream,-.41)*shoulder;
        let downstream=max(0.,-rel.y);
        let spread=.68+.16*downstream;
        let oscillation=sin(3.3*downstream-7.6*t+f32(j));
        let lateral=abs(rel.x-.22*oscillation);
        let eddy=smoothstep(.35,1.4,downstream)*exp(-.34*downstream-lateral*lateral/(spread*spread));
        v+=vec2f(.55*oscillation,1.45)*eddy;
        lip=max(lip,edge*approach);
        jet=max(jet,shoulder*(.74+.26*upstream));
        wake=max(wake,eddy);
        shade=min(shade,.45+.55*smoothstep(.79,1.64,radius));
    }
    return Reach(clamp(v,vec2f(-2.4),vec2f(2.4)),depth,lip,wake,jet,shade);
}

// The valley sky takes RGB. Alpha stores a top-down view of the foam.
// (0,0) holds a negative timestamp so old sky data never enters the river.
fn foamSize()->vec2i {
    return min(vec2i(textureDimensions(previous)),vec2i(768,352));
}
fn foamUV(p:vec2f)->vec2f {
    return vec2f((p.y-1.)/12.,p.x/5.5+.5);
}
fn readCell(i:vec2i,limit:vec2i)->vec4f {
    if(any(i<vec2i(0)) || any(i>limit) || all(i==vec2i(0))){return vec4f(0.);}
    return textureLoad(previous,i,0);
}
fn foamAt(p:vec2f)->f32 {
    let size=foamSize();
    return sampleFlow(foamUV(p)*vec2f(size)-.5,size-1).a;
}
