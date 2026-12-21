fn landSky(rd:vec3f,_t:f32)->vec3f {return valleySky(rd);}

fn lakeCrystal(point:vec3f,n:vec3f,rd:vec3f,s:vec4f)->vec3f {
    let ior=glassIOR();
    let reflected=reflect(rd,n);
    let edge=crystalEdge(point,s);
    var p=point;
    var d=refract(rd,n,1./ior);
    var tint=vec3f(.61,1.,1.);
    var c=vec3f(.0,.065,.107);
    for(var j=0;j<4;j++){
        let start=p+d*.0001;
        let exitFace=crystalHit(start,d,s);
        if(exitFace.w>=1e3){break;}
        p=start+d*exitFace.w;
        tint*=exp(-vec3f(2.2,.31,.22)*exitFace.w);
        let outRay=refract(d,-exitFace.xyz,ior);
        if(dot(outRay,outRay)>.5){
            let back=alpineRidge(outRay.xy/max(abs(outRay.z),.32),valleySky(outRay));
            let fire=vec3f(1.32,.26,.019)*surfaceHeat()*smoothstep(.06,.82,-outRay.y);
            c+=back*tint*.78+fire;
            break;
        }
        d=reflect(d,exitFace.xyz);
        c+=tint*vec3f(.012,.092,.11);
    }
    let fres=.045+.82*pow(saturate(1.+dot(n,rd)),5.);
    c=mix(c,valleySky(reflected),fres);
    c+=vec3f(.0,.27,.29)*max(.0,n.y)+vec3f(.91,1.15,1.4)*edge*.57;
    return c+vec3f(1.,.86,.48)*6.*pow(saturate(dot(fieldSun(),reflected)),100.);
}
// Elliptical boulders use the same clipping planes as the crystal, fixed to the bank.
fn shoreStones(ro:vec3f,rd:vec3f,far:f32,base:vec3f)->vec3f {
    if(rd.y>=-.067){return base;}
    var color=base;
    var limit=far;
    for(var j=0;j<9;j++){
        let rock=stones[j];
        let scale=vec3f(.89,1.46,1.)/rock.w;
        let start=(ro-rock.xyz)*scale;
        let dir=rd*scale;
        let nearest=-dot(start,dir)/dot(dir,dir);
        let delta=start+dir*nearest;
        let shadow=length((ro+far*rd-rock.xyz)*scale);
        if(shadow<1.47){color*=.67+.33*smoothstep(.8,1.47,shadow);}
        if(dot(delta,delta)>1.){continue;}
        var t=-1e3;
        var end=1e3;
        var n=vec3f(0.,1.,0.);
        for(var i=0;i<10;i++){
            let axis=crystalPlanes[i];
            let rate=dot(axis,dir);
            let normal=select(-axis,axis,rate>0.);
            let offset=dot(start,normal);
            let enter=(-crystalInradius-offset)/max(.00001,abs(rate));
            if(enter>t){t=enter;n=-normal;}
            end=min(end,(crystalInradius-offset)/max(.00001,abs(rate)));
        }
        if(t>0. && t<min(limit,end)){
            limit=t;
            let light=saturate(dot(normalize(n*scale),fieldSun()));
            color=mix(vec3f(.017,.024,.057),vec3f(.196,.142,.131),.27+.64*n.y)+vec3f(.36,.22,.092)*light;
            color*=.59+.41*smoothstep(.0,.12,ro.y+t*rd.y);
        }
    }
    return color;
}
fn polyValley(uv:vec2f,t:f32)->vec3f {
    let ro=vec3f(.24*sin(.62*t),1.24+.06*sin(t),.38*sin(.49*t));
    let s=vec2f((uv.x-.5)*fieldAspect(),.457-uv.y);
    let rd=normalize(vec3f(s,1.18));
    let gem=vec4f(1.40,.91+.14*sin(t*1.51),3.12,.46);
    let facet=crystalHit(ro,rd,gem);
    let terrain=alpineTerrain(ro,rd,false);
    let water=waterDistance(ro,rd,terrain.w,t);
    let dist=min(water,terrain.w);
    if(facet.w<min(dist,100.)){
        return alpineColor(lakeCrystal(ro+facet.w*rd,facet.xyz,rd,gem));
    }
    let point=ro+rd*dist;
    var c=alpineRidge(rd.xy/rd.z,valleySky(rd));
    if(dist<1000.){
        if(water<terrain.w){
            c=polyRiver(point.xz,rd,t);
        } else {
            c=landTone(terrain.xyz,point);
            if(point.x>0. && point.z<6.){
                let rock=polyBasalt(point.xz*2.4,t)*(.61+.72*abs(terrain.x));
                c=mix(rock,c,smoothstep(4.5,6.,point.z));
            }
            c*=.52+.48*smoothstep(.0,.59,length(point.xz-gem.xz));
        }
        c=mix(c,vec3f(.21,.246,.316),smoothstep(14.,46.,dist));
    }
    c=alpinePines(ro,rd,dist,c,false);
    c=alpineGrass(ro,rd,dist,c,false);
    c=shoreStones(ro,rd,dist,c);
    if(s.x>.18 && s.y<.16){
        let pos=vec2f(s.x-.62,s.y+.44);
        c+=coalSparks(pos,t)*smoothstep(.18,.52,s.x)*(1.-smoothstep(-.18,.16,s.y));
    }
    return alpineColor(c);
}
