fn airflow(p:vec3f,c:Cue)->vec4f{
    let t=c.t*c.light.w;let h=p.y;let r=length(p.xz);let a=atan2(p.z,p.x);
    var wall=0.;var lane=0.;var mask=1.;
    if(c.form==1u){
        let z=p.z+.84-1.50*c.body.y;
        wall=h-.36-.23*sin(p.x*3.2-z*3.6-t)-.21*cos(z*4.+p.x);
        lane=z*14.+1.6*sin(p.x*4.-t*1.7);
        mask=(1.-smoothstep(.89,1.47,abs(p.x)))*(1.-smoothstep(.25,.79,abs(z)));
    }else{
        let y=h/(.46+1.24*c.body.z);let phase=a*(3.+f32(c.rank))-h*5.6+t*2.6;
        let radius=select(.53+.38*sin(y*2.25+.18),.17+.73*pow(sat(y),.80),c.form==2u);
        wall=r-radius*c.body.x-.071*sin(phase);
        lane=phase+1.1*sin(2.*a+2.4*y-t);
        mask=1.-smoothstep(.64,1.08,y+.14*cos(a*3.-t));
    }
    let film=bell(wall,.066);let fold=pow(.5+.5*cos(lane),6.);
    let striae=pow(.5+.5*cos(lane*5.4+wall*24.+.45*sin(h*19.-t)),5.);
    let tail=.46+.54*smoothstep(.04,.96,.5+.5*sin(a*2.2+h*5.3-t*1.85));
    let whips=pow(.5+.5*cos(2.12*lane+.8*sin(a*3.-t)),16.);
    let density=film*(.040+fold*.89+fold*striae*2.65+whips*.72)*mask*tail*c.body.w;
    return vec4f(mix(c.paint.rgb,c.light.rgb,.34+.60*striae)*1.27,density);
}

fn sampleVolume(localPosition:vec3f, localTime:f32, emission:f32, ds:f32)->vec4f {
    let body=volumeParams0();
    let extra=volumeParams1();
    let c=Cue(vec4f(1.11,1.1752,6.,0.),vec4f(.095,.32,.29,0.),vec4f(.73,.96,.87,1.14),
              body,vec4f(0.,0.,extra.x,0.),4u,2u,2u,localTime);
    let p=localPosition*vec3f(1.,1.,-1.)/vec3f(1.11,1.1752,1.11);
    let medium=airflow(p,c);
    return vec4f(medium.rgb*emission,medium.a*(3.85/min(1.11,1.1752)));
}
