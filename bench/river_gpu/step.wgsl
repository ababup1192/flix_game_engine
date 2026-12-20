@group(0) @binding(0) var previous: texture_2d<f32>;
@group(0) @binding(1) var updated: texture_storage_2d<rgba16float, write>;
@group(0) @binding(2) var<uniform> params: vec4f;

@group(0) @binding(3) var channel: texture_2d<f32>;

fn readCell(i: vec2i, limit: vec2i) -> vec4f {
    return textureLoad(previous, clamp(i, vec2i(0), limit), 0);
}

fn sampleFlow(p: vec2f, limit: vec2i) -> vec4f {
    let i = vec2i(floor(p));
    let f = fract(p);
    return mix(mix(readCell(i,limit),readCell(i+vec2i(1,0),limit),f.x),
               mix(readCell(i+vec2i(0,1),limit),readCell(i+vec2i(1,1),limit),f.x),f.y);
}

fn bell(v: vec2f) -> f32 {
    return exp(-dot(v,v));
}

// The second tile moves with the subsurface current. It retains air after the film breaks.
fn history(q:vec2f,limit:vec2i)->vec4f {
    let uv=clamp(q,vec2f(0.),vec2f(limit)-0.001);
    let i=vec2i(floor(uv))+vec2i(limit.x+1,0);
    let f=fract(uv);
    let a=textureLoad(previous,i,0);
    let b=textureLoad(previous,i+vec2i(1,0),0);
    let c=textureLoad(previous,i+vec2i(0,1),0);
    let d=textureLoad(previous,i+vec2i(1,1),0);
    return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}

fn wake(p:vec2f,t:f32,center:vec2f,size:f32,phase:f32)->vec3f {
    let swing=sin(6.2831853*(1.34*t+phase));
    let head=center+vec2f(0.28*sin(t*.9+phase),0.09*cos(t*1.2+phase));
    let d=(p-head)/size-vec2f(.39,.042*swing);
    let f=bell(d*vec2f(7.,11.))*params.w*size;
    return vec3f(f, f*swing, f*d.y*swing);
}

// Rotate the gradient of a stream function for small eddies shed by each rock.
fn swirl(q:vec2f,t:f32)->vec2f {
    let a=dot(q,vec2f(12.,4.))-5.1*t;
    let b=dot(q,vec2f(-3.,17.))+2.2*t;
    return vec2f(4.,-12.)*cos(a)*sin(b)+vec2f(17.,3.)*sin(a)*cos(b);
}

// Finite-depth gravity waves on top of the resolved long wave. The first two
// coordinates travel downstream; local velocity skews the crests for a bounded time.
fn packet(q:vec2f,t:f32)->f32 {
    let a = dot(q,vec2f(8.1,3.1))-8.64*t;
    let b = dot(q,vec2f(13.4,-6.9))-12.06*t;
    let c = dot(q,vec2f(22.3,7.7))-15.2*t;
    let d = dot(q,vec2f(31.1,-16.8))-18.6*t;
    let e = dot(q,vec2f(-4.5,18.8))-13.7*t;
    return .0048*sin(a+.48*sin(b))+.0032*sin(b+.53*cos(e))
         + .0016*sin(c+.42*sin(a))+.00084*cos(d)+.0013*cos(e);
}

fn ripples(p:vec2f,t:f32,dv:vec2f,churn:f32)->f32 {
    let travel=p.yx-vec2f(params.y*t,0.);
    let phase=fract(t*1.21+.09*sin(p.y*3.2));
    let q=travel+.033*vec2f(sin(2.7*travel.y+.92*t),sin(4.2*travel.x-1.2*t));
    let f=phase-.5;
    let g=fract(phase+.5)-.5;
    let h=mix(packet(q-.48*f*dv.yx,t),packet(q-.48*g*dv.yx,t),smoothstep(0.,.5,abs(f)));
    let energy=.73+.36*sin(2.6*q.x+1.8*q.y+t)*cos(3.9*q.y-.7*t)+.79*churn;
    let fine=sin(47.*q.x+22.*q.y-18.1*t+sin(19.*q.y))*cos(18.*q.x-39.*q.y-14.3*t);
    return (h+.00088*fine)*energy*min(abs(params.y)*1.5,1.)*smoothstep(0.,.65,t);
}

@compute @workgroup_size(8,8)
fn main(@builtin(global_invocation_id) gid: vec3u) {
    let full=textureDimensions(previous).x==2560u;
    let dims = textureDimensions(previous)/vec2u(select(3u,4u,full),1u);
    if (any(gid.xy >= dims)) { return; }
    let i = vec2i(gid.xy);
    let aux = i+vec2i(i32(dims.x),0);
    let waves = aux+vec2i(i32(dims.x),0);
    textureStore(updated,waves,vec4f(0.));
    textureStore(updated,aux,vec4f(0.));
    if (params.x == 0.) { textureStore(updated,i,vec4f(0.)); return; }
    let limit = vec2i(dims)-vec2i(1);
    let detailed = dims.x>=512u;
    let dx = select(.03125,.015625,detailed);
    let dt = select(1./90.,1./150.,detailed);
    let p = (vec2f(i)+vec2f(0.5))*dx - select(vec2f(4.,3.),vec2f(5.,6.),full);
    let t = params.x;
    let mean = params.y;
    let drive = clamp(params.z,0.,3.);
    let fish = wake(p,t,vec2f(0.),.89,0.)+.55*wake(p,t,vec2f(.86,.68),.64,1.4)
               +wake(p,t,vec2f(-.97,1.05),.70,3.8);
    let current=vec2f(0.,mean);
    let mapped=textureDimensions(channel).x>1u;
    var throat=vec2f(0.);
    if(full && mapped){throat=textureLoad(channel,waves,0).rg;}
    var obstacle=0.;
    var wall=0.;
    var bed=-1.2;
    var normal=vec2f(0.);
    var wakeMask=0.;
    if(mapped){
        let geo=textureLoad(channel,i,0);
        bed=geo.r*1.65-1.45;
        obstacle=geo.g;
        wall=smoothstep(-.078,.015,bed);
        let tx=vec2i(4,0);let tz=tx.yx;
        let gx=textureLoad(channel,max(i-tx,vec2i(0)),0).g-textureLoad(channel,min(i+tx,limit),0).g;
        let gz=textureLoad(channel,max(i-tz,vec2i(0)),0).g-textureLoad(channel,min(i+tz,limit),0).g;
        let d=vec2f(gx,gz);
        normal=d/max(.001,length(d));
        wakeMask=geo.b*(1.-wall);
    }else{
        let a=p-vec2f(-1.8,2.);let b=p-vec2f(2.1,4.);
        let first=length(a)-.68<length(b)-.8;
        let r=select(b,a,first);
        let gap=length(r)-select(.8,.68,first);
        normal=r/max(.001,length(r));
        wall=1.-smoothstep(-.03,.085,gap);
        obstacle=1.-smoothstep(-.1,.26,gap);
        wakeMask=smoothstep(0.,.7,r.y)*bell(vec2f((r.y-.8)*.82,(abs(r.x)-.52)*3.8));
    }
    if (wall>.992) {
        textureStore(updated,i,vec4f(0.,-current,0.));
        return;
    }
    let bank=smoothstep(.01,.52,obstacle);
    // Bound gravity wave speed for the fixed step; retain relief in deep pools.
    let waterDepth=max(.01,-bed);
    let depth=select(.16,.045+.145*smoothstep(.02,1.45,waterDepth),mapped);
    var ahead=0.;
    if(mapped){ahead=textureLoad(channel,min(limit,i+vec2i(0,16)),0).g;}
    let lipPressure=select(0.,max(0.,ahead-obstacle),mapped);
    let pool=smoothstep(.54,1.32,waterDepth)*(1.-wakeMask);
    let riffle=1.-smoothstep(.12,.84,waterDepth);
    let driven=min(1.,abs(mean)*1.5)*smoothstep(0.,.76,t);

    let s = readCell(i,limit);
    let surface = vec2f(i)-(s.yz+current)*(dt/dx);
    let point = vec2f(i)-(s.yz*.58+current)*(dt/dx);
    let film = sampleFlow(surface,limit);
    let old = history(vec2f(i)-(.76*current+.48*s.yz)*(dt/dx),limit);
    let parcel = sampleFlow(point,limit);
    // Differentiate at the backtraced position so rapid transport does not reverse diffusion.
    let l = sampleFlow(point-vec2f(1.,0.),limit);
    let h = sampleFlow(point+vec2f(1.,0.),limit);
    let lo = sampleFlow(point-vec2f(0.,1.),limit);
    let hi = sampleFlow(point+vec2f(0.,1.),limit);
    // Explicit centred gravity waves need viscosity above (sqrt(g*depth)*dt/dx)^2/2.
    let lap = l+h+lo+hi-4.*parcel;
    let grad = vec2f(h.x-l.x,hi.x-lo.x)*(0.5/dx);
    let div = (h.y-l.y+hi.z-lo.z)*(0.5/dx);
    let boundary = vec2f(min(i,limit-i))*dx;
    let absorb = mix(0.66,1.,smoothstep(0.,0.43,min(boundary.x,boundary.y)));

    let lee = min(1.,abs(mean)/.68)*wakeMask;
    let phase = 6.5*p.y-3.7*t+2.7*sin(2.1*p.x);
    let eddy = vec2f(cos(phase),-.55*sin(phase))*lee*abs(mean);
    let curls = swirl(p,t)+.42*swirl(p*1.83,t*1.9);
    let push = eddy*1.7+fish.xy*vec2f(1.6,4.6)+.077*curls*(lee+.5*old.y);
    var v = parcel.yz + 0.186*lap.yz + dt*(push-9.81*grad);
    v = v*(0.988*absorb)+current;
    let shallow=1.-smoothstep(.18,1.27,-bed);
    v.y+=mean*(.009*throat.x+.0028*shallow+.0014*riffle-.0031*lipPressure);
    v.x+=mean*(.0022*sin(1.55*p.y+.57*p.x)+.005*normal.x*lipPressure);
    v -= normal*dot(v,normal)*bank;
    v *= 1.-wall;

    let chop = sin(9.*p.x-6.1*t+sin(3.2*p.y+t))*sin(7.3*p.y+1.6*t);
    let source = 0.0019*chop*abs(mean)+0.012*lee*sin(phase)+fish.z*3.1;
    let level = (parcel.x+0.186*lap.x + dt*(drive*source-depth*div))*0.987*absorb;
    let crest = smoothstep(0.11,0.32,length(grad))*smoothstep(0.002,0.022,level);
    // Aeration at the upstream lip and in the shear layer shed from each shoulder.
    let lip = bank*(1.-wall);
    let localSpeed=length(v);
    let critical=localSpeed*localSpeed/(9.81*max(.055,waterDepth));
    let phaseR=14.7*p.y+2.7*sin(3.1*p.x+.44*p.y)+.73*sin(5.3*p.x+1.6*t);
    let rapid=throat.y*(.65+.35*sin(4.7*p.x+1.1*p.y))+.45*throat.x;
    let roller=smoothstep(.24,1.02,critical+.5*lee+.42*lipPressure+rapid);
    let ridge=sin(phaseR)+.31*sin(2.*phaseR+.49);
    let breaking=roller*smoothstep(.51,1.09,ridge+.21*sin(12.*p.x-3.*t))*driven;
    let standing=(.016*lipPressure+.016*ridge*(.91*roller+.51*lee+.18*riffle)-.006*lee)*driven;
    let surge=sin(4.2*p.y-3.3*t+.82*sin(2.12*p.x+.35*p.y))+.47*cos(5.9*p.y-4.23*t-3.2*p.x);
    let swell=(.003+.005*(1.-pool)+.006*lee+.008*rapid)*surge*driven;
    let shelter=clamp(1.-.38*pool+.45*rapid+.42*lee+.24*riffle,.36,1.56);
    let impact = max(0.,-dot(current,normal));
    let shear = abs((h.z-l.z)-(hi.y-lo.y))*(0.5/dx);
    let churn = smoothstep(0.48,3.6,shear);
    let pulse = sin(19.*p.x-12.*t+sin(22.*p.y))*cos(27.*p.y+3.*t);
    let tumble = .46*lip*(impact*2.1+abs(mean)*.48*abs(normal.x))
        +churn*(0.42+0.89*lee)+lee*.64+2.07*breaking;
    let aerate = (tumble+crest*2.2+abs(fish.y)*0.18)*drive;
    let injection = dt*aerate*max(0.,1.+.89*chop+.82*pulse);
    let air = clamp((old.x*.993+injection*(1.-old.x)*.86)*absorb,0.,1.);
    let turbulence = mix(old.y,max(lee,churn),.061)*absorb;
    let foam = (film.w*.982+(1.-film.w)*(injection*1.62+.0027*air))*absorb;
    let dv = mix(old.zw,v-current,.094);
    let small = (shelter*ripples(p,t,dv,turbulence)+standing+swell+.006*breaking)*absorb*(1.-wall);
    let total=clamp(level,-.096,.096)+small;
    let excess=max(0.,abs(total)-.075);
    let crestHeight=sign(total)*(min(abs(total),.075)+excess/(1.+excess/.032));
    textureStore(updated,waves,vec4f(crestHeight,small,0.,0.));
    textureStore(updated,aux,vec4f(air,turbulence,dv));
    textureStore(updated,i,vec4f(clamp(level,-0.096,0.096),
        clamp(v-current,vec2f(-1.6),vec2f(1.6)),clamp(foam,0.,1.)));
}
