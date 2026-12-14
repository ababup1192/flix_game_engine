fn radiance(p:vec3f,c:Cue)->vec4f{
    let q=p-vec3f(0,.52+.32*c.body.z,0);let a=atan2(q.z,q.x);let r=length(q.xz);
    let t=c.t;let open=c.body.x;let wave=c.form==1u;let sp=c.form==2u;
    let turn=c.residue.z;
    let plane1=q.y+.35*q.x*sin(turn)+.53*q.z*cos(turn);
    let aureole=bell(length(vec2f(r-.58*open,plane1)),.033);
    let plane2=q.y-.71*q.x*cos(turn)-.33*q.z*sin(turn);
    let orbit=bell(length(vec2f(r-.78*open,plane2)),.021);
    let radiant=pow(.5+.5*cos(a*(c.shape.z+2.)-select(.0,6.1*p.y,sp)+turn),15.);
    let beam=bell(r-(.12+max(0.,p.y)*.34),.084)*radiant*(1.-smoothstep(.78,1.71,p.y))*.85;
    let echo=fract(c.t*.69);
    let ring=bell(p.y-.12-.035*sin(a*6.+t),.054)*
             (bell(r-(.25+1.0*c.body.y),.031)+bell(r-(.24+.86*echo),.029)*(1.-echo));
    let helix=bell(r-(.24+.29*p.y),.047)*pow(.5+.5*cos(a*2.-p.y*10.8+turn*2.),10.)*
              smoothstep(.04,.27,p.y)*(1.-smoothstep(1.12,1.88,p.y));
    let heart=exp(-dot(q,q)*14.);
    let density=(select(3.25,1.15,wave)*aureole+select(2.7,.72,wave)*orbit+
                 select(beam,helix*2.35,sp)+heart*.37+select(0.,ring*4.3,wave))*c.body.w;
    return vec4f(mix(c.paint.rgb,c.light.rgb,sat(aureole+orbit+.4*heart+.42*beam))*1.82,density);
}

fn sampleVolume(localPosition:vec3f, localTime:f32, emission:f32, ds:f32)->vec4f {
    let body=volumeParams0();
    let extra=volumeParams1();
    let c=Cue(vec4f(1.03,1.03,8.,0.),vec4f(.83,.43,.085,0.),vec4f(1.,.96,.72,0.81),
              body,vec4f(0.,0.,extra.x,0.),8u,0u,2u,localTime);
    let p=localPosition*vec3f(1.,1.,-1.)/vec3f(1.03,1.03,1.03);
    let medium=radiance(p,c);
    return vec4f(medium.rgb*emission,medium.a*(3.85/min(1.03,1.03)));
}
