// Each layer is at a different distance from the lens. Heights wrap outside
// the viewport so particles have stable identities throughout the shot.
fn embers(pos:vec2f,t:f32,layer:f32)->vec3f {
    let depth=.46+.14*layer;
    let focus=abs(depth-1.);
    let rate=.24+.38*depth;
    let curl=.12*sin(5.*pos.y+t*2.9+layer*.6)+.06*cos(3.*pos.y+t*1.5);
    let p=pos+vec2f(curl-.071*t,rate*t);
    let grid=vec2f(21.,12.)/depth;
    let q=p*grid;
    var light=vec3f(0.);
    for(var j=-1;j<=1;j++){
        for(var i=-1;i<=1;i++){
            let id=floor(q)+vec2f(f32(i),f32(j));
            let r=hash4(vec4u(bitcast<u32>(i32(id.x))+137u*bitcast<u32>(i32(id.y))+u32(layer)*23827u)+vec4u(0u,53u,71u,112u));
            if(r.x>.27) {continue;}
            let angle=6.28*r.y+rate*t*4.;
            let a=id+vec2f(.22,.12)+r.zw*.62+vec2f(.39*sin(angle),.27*cos(angle*1.39));
            let v=vec2f(.071+.39*cos(angle)*4.*rate/grid.x,-rate-.27*sin(angle*1.39)*5.56*rate/grid.y);
            let delta=(q-a)/grid;
            let trail=delta-v*clamp(dot(delta,v)/dot(v,v),-.008,.009);
            let d=length(trail);
            let radius=.00054+.0018*r.z*depth+.022*focus*focus;
            let source=1.-smoothstep(.12,.92,abs(pos.x+curl-.09));
            let life=clamp((1.02+pos.y)*.77+r.w*.88-.53,0.,1.)*(.16+.84*source);
            let spark=1.-smoothstep(radius*.51,radius+.0009,d);
            let halo=exp(-d*132./depth)*.26;
            let heat=mix(vec3f(1.,.066,.004),vec3f(1.8,.97,.28),r.z*r.z);
            let pulse=.73+.27*sin(t*9.+17.*r.y);
            light+=heat*(spark+halo)*life*pulse/(.44+11.*focus*focus);
        }
    }
    return light;
}
fn film(uv:vec2f,t:f32)->vec3f {
    let pos=(uv-.5)*vec2f(1.777778,1.);
    let uvFire=vec2f(pos.x,.56-pos.y);
    let x=uvFire.x-.12*uvFire.y;
    let y=uvFire.y;
    let q=vec3f(x*3.1,y*2.7-t*.84,2.+t*.32);
    let roll=noise3(q*.89)*.60+noise3(q*2.12)*.28+noise3(q*4.2)*.12;
    let eddy=noise3(q*vec3f(2.6,1.6,1.)+3.1*roll)*.65+noise3(q*7.+2.2*roll)*.35;
    let curl=noise3(q*14.+eddy*1.9);
    let plume=exp(-3.*abs(x+.42*(roll-.5)));
    let vapor=vec3f(.042,.082,.139)*smoothstep(.21,.85,roll*.66+.34*eddy);
    var color=vapor+vec3f(.72,.086,.014)*plume*(.08+roll)*exp(-4.5*y);
    let flame=(.28*roll+.34*eddy+.07*curl)*(.67+.61*plume)-y-.121;
    color+=vec3f(1.46,.31,.025)*smoothstep(-.063,.044,flame);
    color+=vec3f(1.5,1.22,.58)*smoothstep(.038,.176,flame);
    for(var i=0;i<10;i++) {color+=embers(pos,t,f32(i));}
    color*=1.19-.61*dot(pos,pos);
    return pow(1.-exp(-1.47*color),vec3f(.71));
}
