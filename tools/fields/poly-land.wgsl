// Angular coordinates keep distant ridges fixed under camera translation.
// The two sides of each peak share a summit and a sloping snow line.
fn alpineRidge(d:vec2f,c:vec3f)->vec3f {
    var color=c;
    let light=fieldSun();
    for(var i=0;i<3;i++){
        let k=f32(i);
        let width=.31+.075*k;
        let shift=.21+.53*k;
        let u=d.x/width+shift;
        let cell=floor(u);
        let x=fract(u);
        let seed=hash21(vec2f(cell,4.+k));
        let peak=.31+.43*seed;
        let y0=(.092+.065*hash21(vec2f(cell,k)))*(1.-.32*k);
        let y1=(.092+.065*hash21(vec2f(cell+1.,k)))*(1.-.32*k);
        let center=(cell+peak-shift)*width;
        let high=(.188+.16*hash21(vec2f(cell,17.+k))+.07*abs(center))*(1.-.29*k)
            *(.63+.37*smoothstep(.03,.38,abs(center+.1)));
        let side=select((1.-x)/(1.-peak),x/peak,x<peak);
        let edge=mix(select(y1,y0,x<peak),high,side);
        if(d.y>edge){continue;}
        let descent=high-d.y;
        let radial=(x-peak)*high/max(.00001,descent);
        let ridge=select(-.12,.13,seed>.5);
        let face=select(.0,1.,radial<ridge);
        let sunSide=mix(face,1.-face,smoothstep(-.10,.10,light.x-center));
        let rock=select(.28,-.12,radial<-.25)+select(.0,-.16,radial>.40);
        let mist=saturate(.08+.35*(2.-k)+.29*(1.-smoothstep(.0,high,d.y)));
        let snow=high*(.66+.10*abs(radial)+.125*fract(radial*3.));
        let dark=mix(vec3f(.021,.065,.109),vec3f(.097,.092,.213),mist);
        let warm=mix(vec3f(.072,.197,.154),vec3f(.57,.263,.197),mist);
        color=mix(dark,warm,saturate(sunSide*.79+rock));
        if(i<2 && d.y>snow && high>.158) {
            color=mix(vec3f(.35,.41,.61),vec3f(1.85,1.13,.74),saturate(sunSide+.48*rock));
        }
        color=mix(color,vec3f(.99,.325,.14),.155*mist+.29*exp(-6.*length(d-light.xy)));
        color*=.22+.78*sunPower();
    }
    return color;
}

fn alpineColor(c:vec3f)->vec3f {
    let x=max(vec3f(0.),c*vec3f(1.05,1.,.96));
    return pow(saturate(x*(1.91*x+.06)/(x*(1.89*x+.64)+.14)),vec3f(.454545));
}

fn stripVertex(z:f32,lane:i32,side:f32,grass:bool)->vec3f {
    let k=f32(lane);
    let id=vec2f(z,side*(k+1.));
    let offset=hash21(id)*.20-.1;
    let spread=array<f32,6>(.82,1.17,1.98,3.58,6.74,14.);
    let height=array<f32,6>(-.14,.092,.275,.52,1.24,2.1);
    let x=stripCenter(z)+side*(spread[lane]+offset)*stripWidth(z);
    var y=height[lane]+offset*(.32+k*.95)+.036*k*sin(z*1.83+k);
    if(grass){y=.19*sin(z*.86+x*.83)+.19*sin(x*1.74-z*.48)+.095*k;}
    return vec3f(x,y,z);
}
fn faceDistance(ro:vec3f,ray:vec3f,a:vec3f,b:vec3f,c:vec3f)->f32 {
    let e=b-a;
    let f=c-a;
    let v=cross(ray,f);
    let det=dot(e,v);
    if(abs(det)<1e-7){return 1e4;}
    let m=ro-a;
    let u=dot(m,v)/det;
    if(u<-.00001 || u>1.00001){return 1e4;}
    let n=cross(m,e);
    let w=dot(ray,n)/det;
    if(w<-.00001 || u+w>1.00001){return 1e4;}
    let t=dot(f,n)/det;
    return select(1e4,t,t>.0001);
}
fn panel(ro:vec3f,rd:vec3f,a:vec3f,b:vec3f,c:vec3f,d:vec3f)->vec4f {
    let t=faceDistance(ro,rd,a,b,c);
    let u=faceDistance(ro,rd,b,d,c);
    let n=select(cross(d-b,c-b),cross(b-a,c-a),t<u);
    return vec4f(normalize(n*sign(n.y)),min(t,u));
}
fn alpineTerrain(ro:vec3f,rd:vec3f,grass:bool)->vec4f {
    var surface=vec4f(0.,1.,0.,1e4);
    var z=1.;
    let slope=rd.xy/rd.z;
    for(var row=0;row<21;row++){
        let end=z+min(3.8,.46+.155*z);
        let mid=(z+end)*.5;
        let p=ro.xy+slope*(mid-ro.z);
        if(p.y<-.65){break;}
        let center=stripCenter(mid);
        let dist=abs(p.x-center)/stripWidth(mid);
        if(p.y<.54+dist*.41 && (grass || dist>.22)){
            let s=select(-1.,1.,p.x>center);
            var a=stripVertex(z,0,s,grass);
            var c=stripVertex(end,0,s,grass);
            if(grass){
                let h=panel(ro,rd,stripVertex(z,0,-1.,true),stripVertex(z,0,1.,true),stripVertex(end,0,-1.,true),stripVertex(end,0,1.,true));
                if(h.w<surface.w){surface=h;}
            }
            for(var j=1;j<6;j++){
                let b=stripVertex(z,j,s,grass);
                let d=stripVertex(end,j,s,grass);
                let h=panel(ro,rd,a,b,c,d);
                if(h.w<surface.w){surface=h;}
                a=b;
                c=d;
            }
            if(surface.w<1e3){break;}
        }
        z=end;
    }
    return surface;
}
fn pine(local:vec2f,hue:f32)->vec4f {
    if(local.y<0. || local.y>1. || abs(local.x)>.30){return vec4f(0.);}
    var c=vec4f(0.);
    if(abs(local.x)<.022 && local.y<.34){c=vec4f(.077,.038,.045,1.);}
    for(var j=0;j<3;j++){
        let k=f32(j);
        let base=.14+k*.211;
        let height=.51-.035*k;
        let w=.269-.056*k;
        let v=(local.y-base)/height;
        let x=local.x/w;
        if(v<abs(x)*.165 || v>1.-abs(x)){continue;}
        let gleam=select(.0,.32,x<-.37*(1.-v));
        let face=select(.08,.71,x>.11*(1.-v));
        let tone=(.59+.34*k)*(.54+face+gleam)*(.69+.65*hue);
        c=vec4f(mix(vec3f(.011,.043,.069),vec3f(.082,.276,.137),tone*.62),1.);
        if(x<-.50*(1.-v)){c+=vec4f(.146,.099,.018,0.)*(.23+.37*k);}
    }
    return c;
}
// Same diagonals as panel(). At a fixed depth each triangle reduces to a line.
fn groundHeight(x:f32,z:f32,grass:bool)->f32 {
    var a=1.;
    for(var row=0;row<21;row++){
        let b=a+min(3.8,.46+.155*a);
        if(z>b){a=b;continue;}
        let v=(z-a)/(b-a);
        let mid=mix(stripCenter(a),stripCenter(b),v);
        let s=select(-1.,1.,x>mid);
        var l=stripVertex(a,0,s,grass).xy;
        var m=stripVertex(b,0,s,grass).xy;
        let start=mix(l,m,v);
        if((x-start.x)*s<0.){
            if(!grass){return -1.;}
            let e=stripVertex(a,0,1.,true).xy;
            let f=stripVertex(b,0,-1.,true).xy;
            let g=mix(e,f,v);
            let signX=select(-1.,1.,x>=g.x);
            let edge=mix(stripVertex(a,0,signX,true),stripVertex(b,0,signX,true),v);
            return mix(g.y,edge.y,clamp((x-g.x)/(signX*max(.00001,abs(edge.x-g.x))),0.,1.));
        }
        for(var i=1;i<=5;i++){
            let r=stripVertex(a,i,s,grass).xy;
            let n=stripVertex(b,i,s,grass).xy;
            let end=mix(r,n,v);
            if((end.x-x)*s>=0.){
                let diagonal=mix(r,m,v);
                let left=mix(l,m,v);
                let first=(diagonal.x-x)*s>=0.;
                let p=select(diagonal,left,first);
                let q=select(end,diagonal,first);
                return mix(p.y,q.y,clamp((x-p.x)*s/max(.00001,(q.x-p.x)*s),0.,1.));
            }
            l=r;
            m=n;
        }
        break;
    }
    return -1.;
}
fn alpinePines(ro:vec3f,rd:vec3f,far:f32,sky:vec3f,grass:bool)->vec3f {
    var c=sky;
    let zRows=array<f32,7>(34.,24.,16.,12.,8.,6.8,5.7);
    for(var i=0;i<7;i++){
        let z=zRows[i];
        let d=(z-ro.z)/rd.z;
        if(d>=far && (far>100. || z>ro.z+rd.z*far+3.5)){continue;}
        let p=ro.xy+rd.xy*d;
        let pitch=.60+z*.036;
        let cell=floor(p.x/pitch);
        let seed=hash21(vec2f(cell,z));
        let x=(cell+.45+.10*seed)*pitch;
        let off=abs(x-stripCenter(z))/stripWidth(z);
        if(off<1.49 || (i>=4 && seed<.26)){continue;}
        let size=min(pitch*1.64,(.94+1.94*hash21(vec2f(z,cell+84.)))*(.66+.014*z));
        if(d>=far){
            let v=ro.xz+rd.xz*far-vec2f(x,z);
            let u=v.x-v.y*fieldSun().x/max(.34,fieldSun().z);
            let within=abs(u)/(.14*size)-v.y/(1.11*size);
            if(within<1.){c*=mix(vec3f(.37,.51,.69),vec3f(1.),smoothstep(.87,1.,within));}
            continue;
        }
        if(abs(x-p.x)>.30*size || p.y>size+2.3){continue;}
        let foot=groundHeight(x,z,grass)-.038;
        let tree=pine((p-vec2f(x,foot))/size,seed);
        if(tree.a>.0){
            let fog=saturate((z-5.)*.022);
            c=mix(tree.rgb,vec3f(.229,.236,.355),fog)*(.12+.88*sunPower());
        }
    }
    return c;
}
fn alpineGrass(ro:vec3f,rd:vec3f,dist:f32,ground:vec3f,grass:bool)->vec3f {
    if(rd.y>-.026 || dist>32.){return ground;}
    var c=ground;
    for(var j=0;j<20;j++){
        let z=8.5-.315*f32(j);
        let d=(z-ro.z)/rd.z;
        if(d>dist || d<0.){continue;}
        let p=ro.xy+rd.xy*d;
        if(p.y>.96){continue;}
        let spacing=.19+.014*z;
        let row=.37*f32(j);
        let col=floor(p.x/spacing+row);
        let seed=hash21(vec2f(col,z));
        if(seed<.47){continue;}
        let root=(col+.5-row)*spacing;
        let u=abs(root-stripCenter(z))/stripWidth(z);
        if(!grass && (u<1.11 || (z<6. && p.x>.0))){continue;}
        let bottom=groundHeight(root,z,grass);
        let y=p.y-bottom;
        if(y<-.012 || y>.37){continue;}
        let gust=fieldGust(vec2f(root,z))*clamp(fieldWind().x*.32,-1.,1.);
        let v=max(y,.0)/(.08+.24*seed);
        let x=(p.x-root)/spacing-.23*gust*v;
        let left=abs(x+.105+.22*v)*9.+1.49*v;
        let right=abs(x-.11-.186*v)*11.+1.68*v;
        let center=abs(x-.078*v)*7.+v;
        if(min(center,min(left,right))<1.){
            let hue=mix(vec3f(.038,.181,.071),vec3f(.84,.67,.108),seed*.63+.16*v);
            c=hue*select(.49,1.07,x>.04*v)*(.16+.84*sunPower());
        }
    }
    return c;
}
fn landTone(n:vec3f,p:vec3f)->vec3f {
    let tone=saturate(.36+.69*n.x+.55*n.z+.22*sin(.7*p.z+p.x*.22)+.22*dot(n,fieldSun()));
    let hue=mix(vec3f(.012,.092,.091),vec3f(.55,.54,.063),tone);
    return hue*(.18+.82*sunPower())*(.84+.16*fieldGust(p.xz));
}
fn polyMeadow(uv:vec2f,t:f32)->vec3f {
    let u=2.+2.9*sin((t-2.)/2.9);
    let ro=vec3f(.24*u,1.55+.023*sin(t*1.2),.35*u);
    let rd=normalize(vec3f((uv.x-.5)*fieldAspect()-.052+.017*u,.39-uv.y,1.04));
    var c=alpineRidge(rd.xy/rd.z,landSky(rd,t));
    let h=alpineTerrain(ro,rd,true);
    if(h.w<1000.){c=landTone(h.xyz,ro+rd*h.w);}
    c=alpinePines(ro,rd,h.w,c,true);
    return alpineColor(alpineGrass(ro,rd,h.w,c,true));
}
