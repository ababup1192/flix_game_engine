// Coordinates in metres. Camera looks along +Z. Authoring palette is sRGB.
import {writeFileSync} from 'node:fs';
let seed=481;
const r=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
const choose=a=>a[Math.floor(r()*a.length)];
const mul=(c,s)=>c.map(v=>v*s);
const rgb=h=>[16,8,0].map(s=>Math.pow(((h>>s)&255)/255,2.2));
const add=(a,b)=>a.map((v,i)=>v+b[i]);
const paint=[0x081221,0x101d31,0x152639,0x202837,0x192239,0x101628].map(rgb);
const [ink,steel,slate,iron]=paint;
const [ice,pink,gold,blue,red,white,mint]=[0x47eeff,0xff2152,0xffad58,0x438dff,0xff4728,0xe7faff,0x26ffd2].map(rgb);
const shades=[ice,pink,gold,mint,red,ice,pink,blue];
const groups=Object.fromEntries(['blocks','alloy','timber','glow','ground','signs','train','rain','cab','shuttle','ball','lantern'].map(k=>[k,{v:[],i:[]}]));
const fog=rgb(0x23617f);
function quad(key, points, c, n=[0,0,-1], tex=[0,0,1,1]){
 // World-scaled UVs keep aggregate and grain consistent on differently sized panels.
 if(key==='blocks'){
  const [x,y,z]=points[0];
  if(x>3.94 && z<2.9 && y<3.69 && z>-.42)key='timber';
  else if(y<4.15||Math.abs(x)<5.9)key='alloy';
 }
 const g=groups[key],base=g.v.length/11;
 const [u,v,U,V]=tex;
 for(let j=0;j<4;j++){
   const p=points[j], z=p[2], fade=key==='ground'?0:Math.min(.95,Math.max(0,(z-9)/100));
   const col=Array.isArray(c[0])?c[j]:c;
   const tint=add(mul(col,1-fade),mul(fog,fade));
   let tx=j===1||j===2?U:u,ty=j>1?V:v;
   if(['blocks','alloy','timber'].includes(key)){
    const k=key==='timber'?1.25:2.6;
    tx=(Math.abs(n[0])>.6?p[2]:p[0])/k;
    ty=(Math.abs(n[1])>.6?p[2]:-p[1])/k;
    const ambient=.64+.42*Math.min(1,Math.max(0,p[1]*1.5));
    for(let i=0;i<3;i++)tint[i]*=ambient;
   }
   g.v.push(...p,...n,...tint,tx,ty);
 }
 g.i.push(base,base+1,base+2,base,base+2,base+3);
}
function face(k,x,y,z,w,h,c,uv) {
 quad(k,[[x-w/2,y+h/2,z],[x+w/2,y+h/2,z],[x+w/2,y-h/2,z],[x-w/2,y-h/2,z]],c,undefined,uv);
}
function wall(k,x,y,z,d,h,c,s,uv) {
 const a=z+s*d/2,b=z-s*d/2;
 quad(k,[[x,y+h/2,a],[x,y+h/2,b],[x,y-h/2,b],[x,y-h/2,a]],c,[-s,0,0],uv);
}
function floor(k,x,y,z,w,d,c,uv) {
 quad(k,[[x-w/2,y,z+d/2],[x+w/2,y,z+d/2],[x+w/2,y,z-d/2],[x-w/2,y,z-d/2]],c,[0,1,0],uv);
}
function box(x,y,z,w,h,d,c,k='blocks'){
 face(k,x,y,z-d/2,w,h,c);
 if(k!=='blocks'||x+w/2>0)wall(k,x-w/2,y,z,d,h,mul(c,.76),1);
 if(k!=='blocks'||x-w/2<0)wall(k,x+w/2,y,z,d,h,mul(c,.66),-1);
 floor(k,x,y+h/2,z,w,d,mul(c,1.4));
 floor(k,x,y-h/2,z,w,d,mul(c,.38));
}
function tile(i){
 const a=i<16?i%8*256:i%2*1024,b=i<16?(i>>3)*1024:2048+((i-16)>>1)*256;
 return [(a+4)/2048,(b+4)/3072,(a+(i<16?252:1020))/2048,(b+(i<16?1020:252))/3072];
}
function cable(a,b,sag,width,c,k='blocks',steps=18){
 let prev=a;
 for(let i=1;i<=steps;i++){
   const t=i/steps, p=add(mul(a,1-t),mul(b,t));p[1]-=sag*t*(1-t)*4;
   const d=[0,width,0];
   quad(k,[prev,p,add(p,d),add(prev,d)],c);prev=p;
 }
}
// Distant clustered office towers and roof beacons.
for(let i=0;i<50;i++){
 const z=48+r()*100,x=(r()-.5)*z*1.4,w=4+r()*11,H=14+r()*58;
 box(x,H/2,z,w,H,5,choose(paint));
 const window=choose([ice,gold,blue,white]);
 for(let j=2;j<H;j+=1.88)for(let k=-w/2+.55;k<w/2-.3;k+=1.04)
   if(r()<.52)face('glow',x+k,j,z-2.53,.68,.18+r()*.5,mul(window,.09+.68*r()));
 box(x,H+2,z,.09,5,.1,iron);
 face('glow',x,H+4.48,z-.07,.32,.2,red);
 if(i%4===0)face('glow',x-w*.43,H*.68,z-2.55,.14,H*.59,window);
}
// Street canyon, inset shopfronts, illuminated upper floors, projecting signs.
for(const s of [-1,1]){
 const X=d=>s*d;
 for(let j=0;j<9;j++){
  const z=6.9+j*6.7+(s===1?.85:0), H=13+r()*22,trim=choose(paint);
  const sign=j===0?(s===1?1:0):(j*3+(s===1?3:1))%16;
  const hue=shades[sign%8], tint=add(steel,mul(hue,.09));
  box(X(9),H/2,z,5.5,H,6.55,trim);
  for(let y=4.5;y<H-1;y+=2.5){
    box(X(6.13),y-.92,z,.33,.13,6.6,iron);
    for(let a=-2.5;a<3;a+=1.25){
     wall('blocks',X(6.225),y,z+a,1.12,1.65,ink,s);
     if(r()<.55){
      const c=mul(choose([gold,white,ice,blue]),.02+r()*.29);
      wall('glow',X(6.206),y,z+a,1,1.37,[c,c,mul(c,.31),mul(c,.31)],s);
      for(let q=0;q<4;q++)wall('blocks',X(6.19),y+.53-q*.085,z+a,1.08,.022,iron,s);
     }
    }
  }
  for(let a=-3;a<3.1;a+=1.5){
   box(X(5.98),1.66,z+a,.27,3,.10,iron);
   box(X(6.05),1.01,z+a+.68,.24,1.7,1.34,ink);
   const c=mul(j%3===1?ice:gold,.4+r()*.55);
   wall('glow',X(6.02),2.33,z+a+.69,1.38,1.41,[c,c,mul(c,.11),mul(c,.19)],s);
   for(let h=0;h<7;h++)wall('blocks',X(5.99),1.75+r()*.43,z+a+.15+h*.17,.12,.23+r()*.36,mul(iron,2),s);
   box(X(5.98),2.84,z+a+.68,.2,.07,1.38,trim);
  }
  box(X(5.75),3.14,z,1.45,.19,6.48,tint);
  box(X(5.08),3,z,.13,.18,6.47,hue,'glow');
  box(X(5.76),3.66,z,.37,.93,6.46,ink);
  // Inward-facing store signs and fluorescent strips.
  wall('signs',X(5.566),3.64,z,5.84,.81,[1,1,1],s,tile(16+(j+(s===1?1:4))%8));
  for(const h of [3.22,4.1])box(X(5.52),h,z,.06,.023,6.24,hue,'glow');
  const y=4.95+r()*.95, w=j===0?1.15:.77+r()*.5, x=X(4.36),tz=z+.28;
  for(const h of [y-w*1.35,y+w*1.35])box(X(5.46),h,tz,1.94,.082,.145,iron);
  box(x,y,tz,w+.16,3.96*w+.18,.32,tint);
  face('signs',x,y,tz-.17,w,3.96*w,[1,1,1],tile(sign));
  for(const a of [-1,1])box(x+a*(w*.5+.07),y,tz-.08,.03,w*3.94,.12,mul(hue,.6),'glow');
  for(let q=0;q<2;q++){
   const h=y+4.1+q*4.3;
   box(X(5.2),h,z+2,1.08,3.76,.31,slate);
   face('signs',X(5.2),h,z+1.83,.96,3.62,[.8,.8,.8],tile((sign+4+q)%16));
  }
  // Guard rails, utility cabinets and drainpipes.
  for(let a=-3;a<=3;a+=2){
   box(X(3.6),.53,z+a,.086,.92,.09,tint);
   box(X(3.6),.95,z+a,.095,.055,.10,hue,'glow');
  }
  for(const h of [.37,.83])box(X(3.6),h,z,.056,.066,6.07,tint);
  box(X(4.95),1.05,z+2.42,1,1.91,.78,tint);
  for(let a=0;a<10;a++)face('blocks',X(4.95),.6+a*.072,z+2.018,.79,.032,ink);
  face('glow',X(4.95),1.75,z+2.018,.69,.086,hue);
  for(const a of [2.71,2.92])box(X(5.79),6,z+a,.12,12,.13,tint);
  for(let a=-3;a<3.35;a+=.68){
   box(X(4.91),.05,z+a,3.25,.16,.668,add(mul(slate,.36+r()*.4),mul(hue,.023*r())));
   box(X(3.31),.085,z+a,.2,.18,.651,mul(tint,.68));
  }
  for(let a=0;a<4;a++){
   const x=X(3.9+a*.21);
   cable([x,7+a*.22,z-3.36],[x,7+a*.22,z+3.36],.68,.024,ink);
  }
 }
}
// Railway viaduct with a lightbox at the entrance and ribbed soffit.
box(0,5.84,24.5,16,1.25,4.1,iron);
for(const s of [-1,1]){
 box(s*3.96,2.73,23.6,.93,5.5,2.3,slate);
 for(const x of [.34,-.34])face('glow',s*3.96+x,2.64,22.43,.054,4.89,ice);
}
for(let x=-6;x<=6;x+=.45)box(x,5.12,24.45,.145,.21,4.1,steel);
for(const y of [5.32,6.38])face('glow',0,y,22.399,16,.041,ice);
box(0,5.76,22.29,5.3,1.37,.32,ink);
face('signs',0,5.76,22.12,5.12,1.24,[1,1,1],tile(16));
for(let x=-23;x<23;x+=7.3){
 box(x,7.58,24,7.21,2.15,2.2,rgb(0x334668),'train');
 for(const h of [6.98,8.49])face('train',x,h,22.87,7.2,.092,pink);
 for(let j=0;j<6;j++){
  let a=x-2.93+j*1.17;
  face('train',a,7.82,22.86,1.06,1.12,ink);
  face('train',a,7.82,22.84,.97,.99,mul(white,.38+r()*.52));
  face('train',a,7.42,22.82,.33,.22,slate);
 }
 box(x,8.77,24,4.6,.27,1.34,steel,'train');
}
for(let j=0;j<6;j++){
 const z=10.3+j*6.7;
 for(let i=0;i<3;i++)cable([-6,7.9+i*.19,z+i*.14],[6,7.1+i*.34,z+1.4],.9+i*.26,.032,ink);
}
floor('ground',0,0,45,7,84,[1,1,1],[0,-9,1,1]);
// Slanting streaks, duplicated vertically to loop without discontinuity.
for(let i=0;i<5500;i++){
 const x=r()*20-10,y=r()*8,z=-4.8+r()*29,h=.045+r()*.165;
 const c=mul(choose([blue,white,ice]),.048+r()*.19);
 for(let j=0;j<2;j++){
  const a=x+.35*j,b=y+8*j,w=.0025+.00036*z;
  quad('rain',[[a,b,z],[a+w,b,z],[a+w+.044*h,b+h,z],[a+.044*h,b+h,z]],c);
 }
}
// Wet cross street. Narrow painted stripes follow the texture coordinates.
floor('ground',0,0,-1.25,50,8.5,[1,1,1],[0,0,6,1]);
for(const s of [-1,1])floor('ground',s*10,0,8,13,10,[1,1,1],[0,0,2,1]);
const tau=2*Math.PI, sin=Math.sin, cos=Math.cos;
function revolve(k,x,y,z,rings,c,count=20) {
 for(let i=1;i<rings.length;i++){
  const [a,ra]=rings[i-1],[b,rb]=rings[i];
  for(let j=0;j<count;j++){
   const t=j*tau/count,u=(j+1)*tau/count;
   const pt=(h,r,t)=>[x+r*cos(t),y+h,z+r*sin(t)];
   const shade=t=>{
    const center=Math.max(0,-sin(t));
    const helix=.5+.5*cos(t*2-1.1);
    if(k==='lantern')return mul(c,.22+.96*center*center);
    if(k==='blocks'&&z===1.4)return add(mul(c,.12+helix*.66),mul(gold,.67*Math.pow(helix,31)));
    return mul(c,.29+.73*center+.39*Math.pow(Math.abs(cos(t)),14));
   };
   quad(k,[pt(a,ra,t),pt(a,ra,u),pt(b,rb,u),pt(b,rb,t)],[shade(t),shade(u),shade(u),shade(t)],[cos(t),0,sin(t)]);
  }
 }
}
function globe(k,x,y,z,r,c){
 const path=Array.from({length:17},(_,i)=>[-r*cos(i*tau/32),r*sin(i*tau/32)]);
 revolve(k,x,y,z,path,c);
}
// Two silhouettes built from transverse lofts, a glazed roof, bumper slots and four ducted fans.
function vehicle(k,taxi){
 const color=taxi?rgb(0xf79819):rgb(0x6fa8cc),stripe=taxi?ice:pink;
 function hull(segments,c){
  const section=([x,y,w,h])=>[[-.74,-1],[-1,-.3],[-.96,.51],[-.73,1],[.73,1],[.96,.51],[1,-.3],[.74,-1]].map(([a,b])=>[x,y+h*b,w*a]);
  for(let i=1;i<segments.length;i++){
    const A=section(segments[i-1]),B=section(segments[i]);
    for(let j=0;j<8;j++){
     const h=(j+1)%8;
     const v=mul(c,[.18,.53,1.35,.87,.62,.48,.19,.09][j]);
     const edge=add(v,mul(j===2?white:stripe,j===2?.245:.019));
     quad(k,[A[j],B[j],B[h],A[h]],[v,v,edge,edge]);
    }
  }
 }
 hull([[-2.22,-.015,.06,.06],[-2.08,.03,.8,.26],[-1.55,.045,1,.35],[1.04,-.01,.96,.325],[1.87,-.06,.88,.216],[2.16,-.1,.69,.12],[2.2,-.1,.02,.02]],color);
 hull([[-1.77,.24,.87,.02],[taxi?-.91:-1.42,.5,.78,.33],[taxi?.2:.85,.49,.72,.31],[1.28,.22,.82,.025]],rgb(0x13243b));
 hull([[-1.22,.72,.53,.025],[-.79,.82,.61,.05],[taxi?.17:.79,.796,.58,.048],[taxi?.46:1.06,.68,.41,.01]],color);
 for(const side of [-1,1]){
  box(-.06,.5,side*.76,.086,.64,.065,iron,k);
  box(0,.054,side*.983,3.45,.066,.046,ink,k);
  box(.2,.052,side*1.007,2.61,.02,.016,stripe,k);
  box(1.88,.046,side*.76,.39,.095,.165,white,k);
  box(-2.1,.018,side*.68,.23,.145,.26,pink,k);
  for(const px of [-1.44,1.39]){
    const pz=side*.88;
    revolve(k,px,0,pz,[[-.45,.34],[-.38,.44],[-.19,.45],[-.1,.41],[.04,.33],[.05,0]],iron);
    revolve(k,px,0,pz,[[-.414,.42],[-.368,.445]],stripe);
    revolve(k,px,0,pz,[[-.53,.27],[-.48,.35],[-.44,.35]],mul(stripe,.62));
    revolve(k,px,0,pz,[[-.55,0],[-.55,.25]],white);
  }
 }
 for(let i=0;i<6;i++)box(-1.89+i*.052,.12,-.966,.027,.125,.04,slate,k);
 box(-1.05,-.295,0,1.88,.11,1.24,ink,k);
 // Heat exchanger and anti-gravity drivetrain exposed from street level.
 for(let i=0;i<14;i++){
   box(-1.08+i*.149,-.365,0,.092,.06,1.22,mul(steel,2.6),k);
   box(-1.08+i*.149,-.403,-.36,.064,.02,.095,i%3?blue:white,k);
 }
 for(let j of [-1,1]){
   box(.15,-.314,j*.651,3.36,.129,.094,slate,k);
   box(.15,-.39,j*.66,3.32,.022,.032,mul(stripe,.66),k);
   box(.57,.181,j*.95,.254,.04,.053,iron,k);
   for(let x of [-1.44,1.39])for(let n=0;n<10;n++){
     const t=n*tau/10;
     box(x+.371*cos(t),-.447,j*.88+.371*sin(t),.046,.058,.042,ink,k);
   }
 }
 if(taxi){box(-.36,.92,0,.65,.18,.34,ink,k);face(k,-.36,.93,-.175,.56,.12,gold)}
}
vehicle('cab',true);vehicle('shuttle',false);
// Textured rubber with moulded seams, a cool rim and soft overhead fill.
function ballPoint(a,b) {
 const nx=cos(a)*cos(b),ny=sin(b),nz=sin(a)*cos(b);
 const seam=Math.abs(ny)<.035||Math.abs(ny-.59)<.026||Math.abs(ny+.59)<.026||Math.abs(nx+.13)<.04||Math.abs(nx-.57+.5*ny*ny)<.037;
 const light=Math.max(0,-nx*.5+ny*.76-nz*.35);
 const c=mul(seam?ink:rgb(0xe26222),.10+.87*light+.058*r());
 const rim=mul(ice,.6*Math.pow(Math.max(0,-nx*.91+ny*.36-nz*.15),11));
 const spec=mul(gold,.55*Math.pow(Math.max(0,-nx*.5+ny*.57-nz*.65),55));
 return [[nx*.23,ny*.23,nz*.23],add(c,add(rim,spec)),[nx,ny,nz]];
}
for(let i=0;i<96;i++)for(let j=-32;j<32;j++){
 const a=i*tau/96,b=j*tau/128;
 const p=[ballPoint(a,b),ballPoint(a+tau/96,b),ballPoint(a+tau/96,b+tau/128),ballPoint(a,b+tau/128)];
 quad('ball',p.map(v=>v[0]),p.map(v=>v[1]),p[0][2]);
}

for(const [h,rad,col] of [[-.56,.018,ink],[-.91,.12,iron],[-1.68,.17,ink]])
 revolve('lantern',0,h,0,[[0,rad],[h===-.56?.56:.14,rad]],col);
revolve('lantern',0,-1.22,0,[[-.38,.14],[-.29,.25],[-.16,.31],[.13,.31],[.32,.24],[.39,.12]],rgb(0xff481b));
for(let i=-5;i<=5;i++){
 const y=i*.063,a=.324-.088*Math.pow(i/5,4);
 revolve('lantern',0,-1.22,0,[[y,a],[y+.009,a]],rgb(0x882525));
}
// Timber noodle stall, enamel menu, striped fabric roof, stools, bowls and copper stockpot.
const wood=rgb(0x8a4226), brass=rgb(0xd78944), canvas=rgb(0xa32120);
box(5.94,.52,1.45,3.36,1.04,1.49,wood);
for(let j=0;j<25;j++)box(4.34+j*.133,.55,.684,.09,.94,.055,mul(wood,.29+r()*.6));
box(5.92,1.08,1.39,3.66,.13,1.83,brass);
for(const x of [4.37,7.52])for(const z of [.65,2.23])box(x,1.81,z,.092,3.55,.092,wood);
box(5.9,3.64,.45,4.44,.095,.13,ink);
box(5.94,2.22,2.23,3.12,1.9,.13,iron);
for(let i=0;i<11;i++){
 const x=4.26+i*.33;
 const c=i%2===0?canvas:rgb(0xe1b184);
 quad('blocks',[[x,3.29,1.37],[x+.33,3.29,1.37],[x+.33,2.87,.1],[x,2.87,.1]],c);
 box(x+.16,2.71,.11,.324,.33,.06,mul(c,.8));
 box(x+.15,2.05,2.08,.26,.68,.038,brass);
 for(let j=0;j<5;j++)face('blocks',x+.15,2.28-.11*j,2.054,.13*r()+.036,.071,ink);
}
face('signs',5.95,2.86,.051,2.55,.58,[1,1,1],tile(17));
box(5.9,2.63,.42,3.12,.054,.057,gold,'glow');
for(let i=0;i<3;i++){
 const x=4.88+i*.98;
 revolve('blocks',x,0,-.02,[[.01,.25],[.065,.26],[.09,.06],[.62,.05],[.65,.25],[.75,.25],[.76,0]],i===1?brass:canvas);
 revolve('blocks',x,1.15,.84,[[0,.085],[.1,.152],[.125,.155],[.115,0]],rgb(0xe5d7bf));
}
revolve('blocks',7.12,1.14,1.4,[[0,.325],[.51,.33],[.53,.36],[.6,.04],[.65,.05]],rgb(0xba7f53));
// A vending kiosk, station stairs, handrails and weathered concrete on the opposite corner.
box(-6.2,.12,1.68,5.6,.24,2.85,slate);
for(let i=0;i<12;i++)box(-7.35,.29+i*.136,1.08+i*.26,2.4,.18,.32,mul(iron,1.36));
for(const x of [-8.62,-6.06]){
 for(let j=0;j<=4;j++)box(x,.77+j*.39,1+j*.75,.06,1.11,.06,steel);
 cable([x,1.31,1],[x,2.86,4],0,.067,ice,'glow');
}
box(-4.81,1.52,1.47,1.44,2.58,1.1,mul(blue,.48));
box(-4.81,2.845,1.47,1.49,.078,1.13,iron);
box(-4.81,2.64,.89,1.22,.131,.065,ink);
face('glow',-4.81,2.64,.853,1.04,.045,ice);
for(let i=0;i<8;i++)face('alloy',-4.28,.375+i*.048,.849,.145,.02,ink);
box(-4.31,1.04,.823,.23,.36,.126,slate);
face('glow',-4.31,1.151,.752,.137,.041,mint);
box(-4.81,1.5,.905,1.37,2.43,.055,slate);
face('glow',-4.81,1.95,.87,1.21,1.16,mul(ice,.62));
for(let i=0;i<3;i++)for(let j=0;j<7;j++){
 const x=-5.32+j*.17,y=1.44+i*.374;
 revolve('blocks',x,y,.799,[[0,.053],[.193,.056],[.23,.03],[.26,.03]],choose(shades));
 face('glow',x,y+.121,.733,.084,.055,white);
 box(x,y-.03,.79,.17,.046,.18,steel);
}
box(-4.81,.54,.865,1.04,.29,.07,ink);
face('signs',-4.81,1.08,.818,1.08,.25,[1,1,1],tile(18));
for(const x of [-8.76,-5.79])box(x,1.48,1.27,.128,3.08,.124,steel);
box(-6.77,3.03,1.44,4.9,.16,2.88,iron);
for(let i=0;i<7;i++)box(-6.77,2.93,.26+i*.383,4.6,.05,.063,ice,'glow');
face('signs',-5.98,3.32,-.04,2.83,.71,[1,1,1],tile(19));
// Small awning braces, hanging blind, spice jars and steam vent.
for(const x of [4.44,7.51])cable([x,2.94,.22],[x+.26,2.52,.63],0,.052,wood,'timber');
for(let j=0;j<5;j++){
 const x=5.45+j*.16;
 revolve('timber',x,1.14,.91,[[0,.048],[.13,.051],[.15,.038],[.24,.023]],j%2?canvas:slate);
 face('signs',x,1.23,.851,.071,.12,[1,1,1],tile(j));
}
revolve('alloy',7.12,1.14,1.4,[[.513,.34],[.534,.36],[.554,.34]],iron);
for(let i=0;i<7;i++){
 const x=4.65+i*.421;
 box(x,2.345,.424,.409,.494+.037*sin(i*2),.034,mul(canvas,.71+.22*r()));
 face('signs',x,2.38,.397,.184,.325,[1,1,1],tile(4+i));
}
// Corner buildings. Offset depths, window breaks and roof silhouettes are independent of the canyon.
for(const s of [-1,1]){
 for(let j=0;j<5;j++){
  const x=s*(9.6+j*4.65),z=3.7+r()*1.7,H=9+r()*14,c=j%2?blue:s===1?pink:ice;
  box(x,H/2,z+2.2,4.6,H,4.4,choose(paint));
  for(let y=4;y<H-.8;y+=1.92){
   box(x,y-.8,z-.18,4.46,.13,.31,iron);
   for(let i=-2;i<=2;i++){
    const a=x+i*.84;
    face('blocks',a,y,z-.037,.82,1.43,ink);
    if(r()<.67){
     const q=mul(choose([c,gold,white]),.09+r()*.41);
     face('glow',a,y,z-.055,.72,1.28,[q,q,mul(q,.34),mul(q,.25)]);
    }
    if(i===2||i===-2)box(a,y,z-.28,.17,1.85,.49,slate);
   }
  }
  for(let j=0;j<4;j++)box(x-1.88+j*.17,H*.52,z-.4,.071,H*.94,.095,mul(c,j%2?.39:.16),'glow');
  if(j<2){
   const h=j===0?5.83:8.24;
   box(x,h,z-.46,3.92,1.21,.22,ink);
   face('signs',x,h,z-.59,3.81,1.08,[1,1,1],tile(s<0?20+j:22-j));
  }
 }
 // Light rail tracks, aerial lines and ceramic insulators.
 for(let i=0;i<4;i++)cable([s*3.86,7.7+i*.26,5.6],[s*14,10+i*.3,2],1.1+i*.16,.024,ink);
}
// Traffic signals and a striped stop line on the rain-slick crossing.
for(let i=-4;i<=4;i++){
 const x=i*.75;
 for(let j=0;j<12;j++){
  const a=x+.044*r(),z=.51+j*.147;
  floor('alloy',a,.012,z,.43+r()*.042,.149,mul(rgb(0x96acb6),.26+.36*r()));
 }
}
for(const s of [-1,1]){
 const x=s*3.42,z=3.68;
 revolve('alloy',x,0,z,[[0,.154],[.36,.136],[.41,.075],[3.83,.064],[3.87,.001]],iron);
 box(x-.49*s,3.72,z,.98,.082,.087,slate);
 box(x-.82*s,3.53,z,1.04,.39,.258,ink);
 for(let i=0;i<3;i++)globe('glow',x-.82*s+(i-1)*.293,3.54,z-.125,.112,i===(s===1?0:2)?(s===1?pink:mint):iron);
}
// Irregular street tree at the warm corner, violet edge light from the building behind it.
function branch(a,b,w){
 const d=[w,0,0];
 quad('blocks',[a,b,add(b,mul(d,.53)),add(a,d)],rgb(0x31232d));
}
function leaves(x,y,z,size){
 for(let j=0;j<35;j++){
  const a=[x+(r()-.5)*size,y+(r()-.5)*size*.72,z+(r()-.5)*size];
  const h=.054+r()*.108,w=r()*.162;
  const c=mul(choose([rgb(0x318c72),rgb(0x155565),rgb(0x55b391),rgb(0x516252)]),.22+r()*.67);
  quad('blocks',[a,add(a,[w,h,0]),add(a,[2*w,h*.75,.12]),add(a,[w,-h*.1,.06])],c);
 }
}
for(let i=0;i<2;i++){
 const x=i?10.55:-9.5,z=i?2.95:3.19;
 branch([x,0,z],[x+.28,4.8,z],.27);
 for(let j=0;j<34;j++){
   const b=[x+(r()-.5)*4.3,3.3+r()*2.23,z+r()*.79];
   branch([x+.17,2+r(),z],b,.063);
   leaves(...b,1.03);
 }
}
for(const [key,g] of Object.entries(groups)){
 const data=Buffer.alloc(8+4*(g.v.length+g.i.length));
 data.writeUInt32LE(g.v.length/11);data.writeUInt32LE(g.i.length,4);
 g.v.forEach((v,i)=>data.writeFloatLE(v,8+i*4));
 g.i.forEach((v,i)=>data.writeUInt32LE(v,8+4*(g.v.length+i)));
 writeFileSync('assets/'+key+'.bin',data);
 console.log(key,g.v.length/11,'vertices',g.i.length/3,'triangles');
}
