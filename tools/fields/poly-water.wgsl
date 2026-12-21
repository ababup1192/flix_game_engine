// Advect the triangulation along the channel. The first axis of packet is
// downstream, so convert the vertex back to world Z before sampling it.
fn riverVertex(grid:vec2f,t:f32)->f32 {
    let q=vec2f(grid.x-.37*grid.y,grid.y+.18*grid.x)/1.0666;
    return packet(vec2f(1.21*t-q.y,q.x),t)+.006*(hash21(floor(q*29.))-.5);
}
fn waveFace(p:vec2f,t:f32)->vec3f {
    let spacing=vec2f(.114,.145);
    let q=vec2f(p.x-stripCenter(p.y),p.y+1.21*t);
    let uv=vec2f(q.x+.37*q.y,q.y-.18*q.x)/spacing;
    let f=fract(uv);
    let side=select(1.,-1.,f.x+f.y>1.);
    let origin=(floor(uv)+.5-.5*side)*spacing;
    let a=riverVertex(origin,t);
    let dx=riverVertex(origin+vec2f(spacing.x*side,0.),t)-a;
    let dz=riverVertex(origin+vec2f(0.,spacing.y*side),t)-a;
    let h=a+dot(vec2f(dx,dz),.5+side*(f-.5));
    let gradient=side*vec2f(dx,dz)/spacing;
    let dxWorld=gradient.x-.18*gradient.y;
    return vec3f(dxWorld,.37*gradient.x+gradient.y-stripSlope(p.y)*dxWorld,h);
}
fn waterDistance(ro:vec3f,rd:vec3f,terrain:f32,t:f32)->f32 {
    let flat=ro.y/max(.000001,-rd.y);
    if(flat>14. || flat>terrain+.56){return flat;}
    let p=ro.xz+rd.xz*flat;
    let flow=currentAt(p,t);
    let surge=.036*flow.lip+.016*flow.spray;
    let height=surge+waveFace(p,t).z*(1.+flow.wake+flow.spray);
    return flat+height*(1.-smoothstep(8.,14.,flat))/rd.y;
}

// Pebbles stay on the bed. Only the refracted ray and caustics move.
fn riverBed(p:vec2f,t:f32)->vec3f {
    let q=p*vec2f(4.3,4.8);
    let d=cells(q);
    let pebble=smoothstep(.02,.14,d.y-d.x)*(1.-smoothstep(.36,.66,d.x));
    let gravel=mix(vec3f(.087,.16,.19),vec3f(.55,.41,.22),noise2(q*.73));
    let stone=mix(vec3f(.04,.081,.077),gravel,pebble);
    let light=cells(p*3.4+vec2f(.08*sin(5.*p.y+t),.33*t));
    let beam=1.-smoothstep(.01,.09,light.y-light.x);
    return stone*(.7+.65*noise2(q*1.3)+beam*.78*sunPower());
}

// Blend two short stretches of local advection so foam can bend around a
// boulder without the bubble texture stretching indefinitely.
fn froth(p:vec2f,v:vec2f,phase:f32)->f32 {
    let q=(p-v*((phase-.5)*.65))*vec2f(26.,12.);
    let d=cells(q);
    let lace=1.-smoothstep(.04,.19,d.y-d.x);
    return noise2(q*.54)+.34*lace;
}
fn polyRiver(p:vec2f,rd:vec3f,t:f32)->vec3f {
    let flow=currentAt(p,t);
    let detail=1.-smoothstep(6.,14.,p.y);
    let face=waveFace(p,t);
    let q=vec2f(p.x-stripCenter(p.y),p.y+1.3*t);
    let swell=sin(12.*q.y+4.*q.x+2.6*noise2(q*3.));
    let riffle=noise2(q*vec2f(13.,7.))-.5;
    let slope=(face.xy*(.79+flow.spray+flow.wake)+vec2f(.06,.125)*riffle+vec2f(.014,.021)*swell)
        *(.18+.82*smoothstep(.04,.19,-rd.y));
    let n=normalize(vec3f(-slope.x,1.,-slope.y));
    let ray=refract(rd,n,1./1.333);
    let depth=mix(flow.depth,channelDepth(p+ray.xz*flow.depth),.57);
    let path=depth/max(.36,-ray.y);
    let bed=riverBed(p+ray.xz*path,t);
    let transmittance=exp(-vec3f(4.7,1.95,1.38)*path);
    let water=mix(vec3f(.006,.205,.225),vec3f(.002,.068,.142),smoothstep(.2,1.,depth));
    var c=(water*(1.-transmittance)+bed*transmittance*vec3f(.49,.89,.93))*flow.shade;
    c*=.48+.52*sunPower();
    let reflected=reflect(rd,n);
    let fresnel=.018+.48*pow(saturate(1.+dot(n,rd)),5.);
    c=mix(c,valleySky(reflected),fresnel);
    let sun=saturate(dot(reflected,fieldSun()));
    c+=vec3f(1.,.83,.52)*sunPower()*(.085*pow(sun,94.)+1.35*pow(sun,1320.));
    let crest=smoothstep(.8,.99,swell)*smoothstep(.49,.82,noise2(q*vec2f(5.,9.)));
    c+=vec3f(.18,.46,.50)*crest*detail;
    if(detail>0.){
        // Keep the mean drift continuous so the same bubbles do not return
        // every half cycle when the local velocity is constant.
        let phase=fract(t/.65);
        let drift=vec2f(0.,-1.3);
        let moving=p-drift*t;
        let residual=flow.velocity-drift;
        let bubbles=mix(froth(moving,residual,phase),
                        froth(moving+vec2f(3.48,7.83),residual,fract(phase+.5)),
                        smoothstep(0.,1.,abs(2.*phase-1.)));
        let streak=noise2(vec2f(q.x*28.+2.*swell,q.y*4.));
        let density=foamAt(p)+.09*flow.lip+.11*flow.spray;
        let trail=smoothstep(.63,.85,streak)*smoothstep(.10,.33,density);
        let white=smoothstep(.54,.76,density+.85*(bubbles-.64)+.47*trail);
        let mist=saturate(density*1.3);
        c=mix(c,vec3f(.095,.52,.56),mist*.52*detail);
        c=mix(c,vec3f(.82,1.21,1.24)*(.51+.73*bubbles),white*detail);
    }
    return c;
}
