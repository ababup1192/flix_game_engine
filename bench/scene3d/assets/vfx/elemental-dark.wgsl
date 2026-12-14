fn gravity(p:vec3f,c:Cue)->vec4f{
    let q=p-darkCenter(c);let a=atan2(q.z,q.x);let r=length(q.xz);let t=c.t;
    let open=c.body.x;let horizon=(.23+.14*c.body.z)*open;
    let tilt=select(.24,.46,c.form==2u);
    let y=q.y+tilt*q.x-.21*q.z+.034*sin(a*3.-3.*t)*r;
    let rr=r/max(.16,open);let outer=1.-smoothstep(.72,1.17,rr);
    let accretion=exp(-abs(y)/(.019+.050*r))*smoothstep(horizon*.88,horizon+.095,r)*outer;
    let noiseArm=noise(vec3f(cos(a)*6.,sin(a)*6.,rr*7.-t*2.));
    let streak=.5+.5*cos(rr*55.+a*3.-t*3.+3.6*noiseArm);
    let disk=accretion*(.22+2.6*streak*streak)*(.51+.49*cos(a+.52));
    // The projected return arc rises behind the silhouette of the event horizon.
    let along=dot(q,right());let vertical=dot(q,up());
    let lensed=bell(length(vec2f(along,vertical*1.09))-horizon*1.29,.024)*
               bell(dot(q,back())+.08,.11)*smoothstep(-.03,.13,vertical);
    let jets=select(0.,bell(r,.025+.025*abs(q.y))*exp(-abs(q.y)*3.6)*(1.-smoothstep(.61,1.12,abs(q.y))),c.form==2u);
    let wake=select(0.,bell(p.y-.12,.050)*bell(length(p.xz-vec2f(q.x*.28,0.))-(.21+1.08*c.body.y),.061),c.form==1u);
    let density=(disk*7.2+lensed*4.4+jets*.85+wake*2.9)*c.body.w;
    let inner=1.-smoothstep(horizon,horizon+.44,r);
    let color=mix(c.paint.rgb,vec3f(1.76,.57,.34),inner*.74+streak*.21);
    return vec4f(color+c.light.rgb*lensed*1.25,density);
}

fn sampleVolume(localPosition:vec3f, localTime:f32, emission:f32, ds:f32)->vec4f {
    let body=volumeParams0();
    let extra=volumeParams1();
    let c=Cue(vec4f(1.02,1.13,6.,0.),vec4f(.175,.054,.36,0.),vec4f(.96,.55,.76,0.84),
              body,vec4f(0.,0.,extra.x,0.),7u,2u,2u,localTime);
    let p=localPosition*vec3f(1.,1.,-1.)/vec3f(1.02,1.13,1.02);
    let medium=gravity(p,c);
    return vec4f(medium.rgb*emission,medium.a*(3.85/min(1.02,1.13)));
}
