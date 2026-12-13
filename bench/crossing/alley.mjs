// A walk down a narrow side street at noon. All fittings are measured in metres.
import {meshes,rgb,mul,add,quad,flat,panel,box,ring,save} from './geometry.mjs';
const {PI,hypot,sin,cos}=Math;
let state=70834;
const rand=()=>((state=(Math.imul(state,1664525)+1013904223)>>>0)/2**32);
const [dark,iron,steel,zinc,white,ivory,red,green,ochre,wood,glass,amber]=
 [0x101217,0x2d3132,0x636767,0xa8a99e,0xeeeede,0xffedd1,0xca301c,0x17534c,0xd99626,0x623e29,0x26343b,0xffb44e].map(rgb);
const block=(...args)=>box('metal',...args);
const uv=i=>[(i%3+.013)/3,(Math.floor(i/3)+.013)/3,(i%3+.987)/3,(Math.floor(i/3)+.987)/3];
const label=(i,x,y,z,w,h,angle=0)=>{
 const u=i<8?i/8:(i%2)*.5,v=i<8?0:.5+Math.floor((i-8)/2)/8;
 panel('shops',x,y,z,w,h,white,angle,[u+.002,v+.003,u+(i<8?.123:.498),v+(i<8?.497:.122)]);
};
const side=(s,d,y,z,w,h,i,c=white)=>panel(i>=6?'shopglass':'lane',s*d,y,z,w,h,c,-s*PI/2,uv(i));
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];
const unit=v=>mul(v,1/hypot(...v));
function pipe(a,b,r,c,n=8){
 const axis=unit(add(b,mul(a,-1))),u=unit(cross(axis,Math.abs(axis[0])<.9?[1,0,0]:[0,1,0])),v=cross(axis,u);
 const norm=i=>add(mul(u,sin(2*PI*i/n)),mul(v,cos(2*PI*i/n)));
 for(let i=0;i<n;i++){
  const A=mul(norm(i),r),B=mul(norm(i+1),r);
  quad('metal',[add(a,A),add(b,A),add(b,B),add(a,B)],c,norm(i+.5));
 }
}
function hoop(center,r,t,c,axis=0,n=28){
 const at=a=>add(center,axis===0?[0,r*sin(a),r*cos(a)]:axis===1?[r*sin(a),0,r*cos(a)]:[r*sin(a),r*cos(a),0]);
 for(let i=0;i<n;i++)pipe(at(2*PI*i/n),at(2*PI*(i+1)/n),t,c,6);
}
// Recessed gutters, concrete paving, drain covers.
for(let j=-1;j<=5;j++){
 const z=2.3+j*4.6;
 flat('lane',0,0,z,4.61,4.61,white,0,uv(0));
 for(let s of [-1,1])for(let n=0;n<8;n++){
  const a=z-2.01+.575*n;
  block(s*1.978,.019,a,.6,.077,.565,zinc);
  block(s*1.605,.004,a,.14,.021,.574,steel);
  for(let t=-4;t<=4;t++)block(s*1.605,.017,a+t*.061,.108,.009,.028,dark);
 }
}
for(const z of [6.91,14.45]){
 const x=z<10?.15:-.49;
 hoop([x,.012,z],.338,.017,iron,1,44);
 for(let i=-15;i<=15;i++){
  const w=Math.sqrt(1-(i/16)**2);
  block(x,.01,z+i*.02,.66*w,.012,.021,iron);
  for(let j=-6;j<=6;j++)if(Math.abs(j)<6.4*w)block(x+j*.05+(i%2)*.014,.019,z+i*.02,.022,.006,.007,steel);
 }
}
// Ground-floor joinery, service pipes, window reveals and projecting balconies.
for(const s of [-1,1])for(let i=0;i<6;i++){
 const z=4*i+.16, d=2.32+rand()*.13, H=10+rand()*6;
 block(s*(d+1.55),H/2,z,3.06,H,4,iron);
 for(let y=1.68;y<H;y+=3.26){
  const ground=y<3, kind=ground?(s>0?[1,3,4,2,3,4]:[4,1,5,3,1,5])[i]:[2,1,5,1,2,1][(i+(s>0?1:0))%6];
  side(s,d,y,z,4,3.258,kind);
  block(s*(d-.041),y+1.59,z,.185,.113,4,steel);
  if(ground)continue;
  side(s,d-.033,y,z,2.66,1.78,3,mul(white,.44));
  for(let j=-2;j<=2;j++)block(s*(d-.083),y,z+j*.67,.098,1.82,.061,zinc);
  for(let h of [-.91,.35,.91])block(s*(d-.078),y+h,z,.103,.074,2.76,zinc);
  if((i+Math.floor(y))%3&&!(s<0&&i===1&&y<6)){
   block(s*(d-.34),y-.95,z,.82,.112,3.43,steel);
   for(let m=-11;m<=11;m++)block(s*(d-.728),y-.48,z+m*.148,.028,.916,.026,iron);
   for(let m of [-.874,-.052])pipe([s*(d-.73),y+m,z-1.716],[s*(d-.73),y+m,z+1.716],.029,iron);
  }
 }
 for(let j=0;j<3;j++){
  const x=s*(d-.112),t=z-1.82+j*.159;
  pipe([x,0,t],[x,H,t],j===0?.066:.036,j===1?wood:steel,10);
  for(let y=.33;y<9;y+=1.38)ring('metal',x,t,y,j===0?.077:.045,.044,j===0?.077:.045,zinc);
 }
 block(s*(d-.08),.189,z,.19,.29,3.96,steel);
 block(s*(d-.14),2.84,z,.365,.193,3.97,iron);
 for(let m=0;m<2;m++){
  block(s*(d-.24),2.7,z-1.04+m*2.1,.51,.08,.075,steel);
  pipe([s*(d-.36),.19,z+1.56],[s*(d-.36),3.16,z+1.56],.041,iron);
 }
}
// Shop windows sit back from the wood lattice, counter and awning.
for(const [s,z,kind,word] of [[1,8,6,8],[-1,12,8,10],[1,16,6,11]]){
 side(s,2.22,1.396,z,3.55,2.56,kind);
 for(let i=-2;i<=2;i++)block(s*2.163,1.435,z+i*.889,.132,2.59,.074,wood);
 for(let h of [.778,2.09,2.642])block(s*2.152,h,z,.192,.071,3.695,wood);
 side(s,2.047,.44,z,3.67,.738,4);
 block(s*1.965,.82,z,.498,.095,3.73,wood);
 block(s*1.954,2.664,z,.779,.18,3.87,wood);
 label(word,s*1.553,2.663,z,3.78,.415,-s*PI/2);
 for(let m=0;m<17;m++)block(s*1.928,2.861,z-1.79+m*.224,.917,.056,.224,m%2?mul(white,.7):s>0?red:green);
 for(let j of [-1,1]){
  pipe([s*1.78,2.57,z+j*1.09],[s*1.78,2.237,z+j*1.09],.014,iron);
  ring('metal',s*1.78,z+j*1.09,2.136,.17,.131,.043,red,22);
  ring('bulbs',s*1.78,z+j*1.09,2.077,.032,.059,.058,ivory,14);
 }
}
for(let y=1.74;y<17;y+=3.4)for(let j=-1;j<=1;j++){
  panel('lane',j*3.9,y,21.6,3.9,3.41,white,0,uv(y<3?2:1));
  if(y>3){
   panel('lane',j*3.9,y,21.49,2.86,2.08,zinc,0,uv(3));
   for(let n=-6;n<=6;n++)block(j*3.9+n*.223,y,21.42,.026,2.26,.049,iron);
  }
 }
panel('shopglass',0,1.32,20.86,4.45,2.61,white,0,uv(8));
label(9,0,3.064,20.29,4.47,.851);
for(let j=-10;j<=10;j++)block(.223*j,2.589,20.43,.224,.259,1.15,j%2?green:white);
for(const [s,z,i,h] of [[-1,5.96,1,3.8],[1,6.48,0,3.54],[1,10.4,2,4.19],[-1,11.2,4,3.68],[1,13.66,3,3.38],[-1,15.65,7,4.41],[1,17.6,6,3.26]]){
 const d=1.46+rand()*.33;
 for(let j of [-1,1])block(s*(d+2.36)/2,h+j*.55,z,2.36-d,.052,.061,iron);
 block(s*d,h,z,.541,1.693,.237,iron);
 label(i,s*d,h,z-.122,.503,1.65);
 for(let j of [-1,1])block(s*d+j*.271,h,z-.122,.027,1.707,.034,zinc);
}
// Sagging service bundles with individual drops and tie-downs.
for(let i=0;i<7;i++)for(let j=0;j<6;j++){
 const z=3.43+i*2.65,y=5.04+(i%3)*.89+j*.093,sag=.41+rand()*.36,bend=(rand()-.5)*2.06;
 const at=u=>[4.74*(u-.5),y-4*sag*u*(1-u)+u*.53,z+bend*u+j*.054];
 for(let n=0;n<16;n++)pipe(at(n/16),at((n+1)/16),j%2?.016:.026,dark,6);
}
for(const s of [-1,1])for(let j=0;j<7;j++)pipe([s*1.8,4.76+j*.088,-2],[s*1.8,4.79+j*.088,21.56],.021,dark,6);
// Enamel drinks machine with the bottle rack recessed behind the bezel.
block(-1.95,.971,4.13,.781,1.87,1.21,red);
block(-1.535,1.288,4.13,.072,1.161,1.116,iron);
side(-1,1.49,1.284,4.13,1.065,1.089,7);
for(let j=-1;j<=1;j++){
 block(-1.478,1.069+j*.337,4.13,.043,.028,1.065,white);
 for(let n=-3;n<=3;n++)box('bulbs',-1.448,1.068+j*.337,4.13+n*.148,.016,.017,.062,n%3?ivory:amber);
}
block(-1.521,.314,4.13,.103,.237,.823,iron);
block(-1.455,.332,4.13,.036,.121,.73,dark);
block(-1.519,.63,4.42,.106,.169,.264,steel);
block(-1.46,.626,4.42,.036,.052,.181,dark);
// Raised trim and a cooling vent on the side of the machine.
for(let x of [-2.291,-1.597])block(x,.971,3.514,.019,1.842,.016,mul(red,.6));
for(let j=0;j<15;j++)block(-1.944,.273+j*.022,3.515,.416,.013,.02,iron);
label(10,-1.947,1.617,3.50,.635,.174);
for(let j=0;j<3;j++)block(-1.94,1.036+j*.041,3.515,.745,.024,.014,white);
for(const [x,z] of [[1.38,6.69],[1.425,8.41],[1.48,9.29],[-1.42,11.42],[1.31,16.7]]){
 for(let i=0;i<4;i++){
  const a=PI*i*.5+z;
  pipe([x+.249*sin(a),.014,z+.249*cos(a)],[x+.144*sin(a),.448,z+.144*cos(a)],.024,red);
 }
 hoop([x,.18,z],.207,.012,steel,1);
 ring('metal',x,z,.416,.203,.058,.209,red,24);
 ring('metal',x,z,.474,.209,.027,.001,red,24);
}
// Vendor crates, a freestanding menu and paper lanterns.
function crate(x,y,z,c){
 for(let i of [-1,1]){
  for(let j of [-1,1])block(x+i*.24,y+.142,z+j*.175,.047,.286,.039,c);
  for(let j=0;j<4;j++){
   block(x,y+.031+j*.074,z+i*.179,.53,.058,.027,c);
   block(x+i*.255,y+.031+j*.074,z,.027,.058,.39,c);
  }
 }
 for(let j=0;j<13;j++){
  const X=x+(j%4-1.5)*.105,Z=z+(Math.floor(j/4)-1.3)*.079;
  ring('metal',X,Z,y+.014,.035,.241,.032,green);
  ring('metal',X,Z,y+.255,.032,.096,.014,green);
  ring('metal',X,Z,y+.345,.016,.014,.016,ochre);
 }
}
for(const [x,z,n,c] of [[1.74,5.78,3,ochre],[-1.89,9.9,2,red],[1.79,11.37,2,red],[-1.15,19.53,3,ochre]])for(let j=0;j<n;j++)crate(x,.068+.382*j,z,c);
for(const s of [-1,1])pipe([1.23+s*.25,.015,5.712],[1.23+s*.25,.987,5.964],.031,wood);
block(1.23,.582,5.81,.514,.744,.066,wood);
for(let j=0;j<3;j++)label(12+j,1.23,.82-j*.23,5.771,.473,.205);
for(const [s,z] of [[1,7.11],[1,8.77],[-1,13.4],[1,16.41]]){
 const x=s*1.303,y=2.19;
 pipe([s*2.12,y+.407,z],[x,y+.407,z],.024,iron);
 pipe([x,y+.407,z],[x,y+.25,z],.008,iron);
 for(let n=-10;n<10;n++){
  const radius=j=>.191*Math.sqrt(1-.81*(j/10)**2);
  ring('bulbs',x,z,y+n*.024,radius(n),.024,radius(n+1),n%2?red:mul(red,.61),20);
 }
 for(const m of [-1,1])ring('metal',x,z,y+m*.24-.026,.091,.052,.092,iron,18);
}
// Bicycles with forks, spokes, chain ring, handlebar and basket.
function bicycle(x,z,c){
 const at=(y,d)=>[x,y,z+d];
 for(let d of [-.542,.542]){
  const center=at(.355,d);
  hoop(center,.326,.028,dark,0,38);
  hoop(center,.292,.011,zinc,0,32);
  for(let i=0;i<24;i++){
   const a=i*PI/12;
   pipe(add(center,[i%2?.041:-.041,0,0]),add(center,[0,.294*cos(a),.294*sin(a)]),.0027,steel,4);
  }
  pipe(add(center,[-.069,0,0]),add(center,[.069,0,0]),.032,steel);
 }
 const crank=at(.304,.061), saddle=at(.897,.201),fork=at(.791,-.427);
 for(const [a,b] of [[crank,saddle],[saddle,at(.355,.542)],[crank,at(.355,.542)],[crank,fork],[fork,at(.743,.168)],[fork,at(.355,-.542)],[fork,at(1.048,-.363)]])pipe(a,b,.024,c);
 hoop(crank,.097,.012,steel);
 pipe([x,1.048,z-.363],[x,1.071,z-.36],.031,steel);
 pipe([x-.24,1.07,z-.36],[x+.24,1.07,z-.36],.022,zinc);
 for(const m of [-1,1]){
  pipe([x+.22*m,1.07,z-.36],[x+.23*m,1.05,z-.176],.028,iron);
  block(x+m*.116,.315,z+m*.134,.129,.037,.067,dark);
 }
 block(x,.926,z+.219,.176,.064,.254,dark);
 pipe([x,.78,z-.51],[x,.79,z-.414],.022,steel);
 block(x,.779,z-.638,.312,.027,.224,iron);
 for(let j=0;j<15;j++)for(const m of [-1,1]){
  const X=x+(j-7)*.023;
  pipe([X,.778,z-.637+m*.109],[X,1.009,z-.637+m*.144],.004,iron,4);
 }
 for(let j=0;j<=6;j++)for(const m of [-1,1]){
  block(x,.78+j*.038,z-.637+m*(.11+j*.006),.34,.009,.009,iron);
  block(x+m*.166,.78+j*.038,z-.637,.009,.009,.22+j*.012,iron);
 }
}
bicycle(-1.17,3.34,ochre);
bicycle(-1.57,7.99,red);
bicycle(-1.225,8.17,steel);
// Outdoor condenser grilles, brackets and conduit.
for(const [s,z,h] of [[1,4.13,3.94],[-1,7.34,3.24],[-1,9.67,3.33],[1,12.8,3.57],[-1,14.98,4.12]]){
 const x=1.999*s;
 block(x,h,z,.514,.654,1.05,zinc);
 for(const m of [-1,1])block(x,h-.368,z+m*.373,.81,.075,.054,steel);
 side(s,1.733,h,z-.116,.602,.589,3,steel);
 for(let j=0;j<8;j++)hoop([s*1.712,h,z-.116],.067+j*.032,.006,zinc,0,24);
 for(let i=0;i<6;i++)pipe([s*1.712,h,z-.116],[s*1.712,h+.288*sin(i*PI/3),z-.116+.288*cos(i*PI/3)],.009,zinc);
 for(let j=0;j<13;j++)block(s*1.729,h+.23-j*.039,z+.376,.019,.013,.113,steel);
}
function pot(x,z,r){
 const y=2.36*r;
 ring('metal',x,z,.042,r*.74,y-.042,r,wood,15);
 ring('metal',x,z,y*.88,r*1.103,y*.13,r*1.11,wood,15);
 for(let i=0;i<66;i++){
  const a=rand()*PI*2,R=(.22+rand()*1.86)*r,h=r*(.74+rand()*2.95);
  const w=(.056+rand()*.148)*r;
  const leaf=mul(rgb(i%3?0x43742d:0x939942),.34+rand()*.67);
  const at=(t,v)=>{
   const d=R*t*t,H=y+h*sin(t*(1.33+R/r*.58)),k=w*Math.sin(t*PI)*v;
   return [x+sin(a)*d+cos(a)*k,H-w*.45*Math.abs(v),z+cos(a)*d-sin(a)*k];
  };
  for(let n=0;n<8;n++)for(const m of [-1,1]){
   const lo=n/8,hi=(n+1)/8;
   quad('metal',[at(lo,0),at(hi,0),at(hi,m),at(lo,m)],mul(leaf,(.36+.83*hi)*(m<0?.71:1)),[sin(a),hi,cos(a)]);
  }
 }
}
for(const [x,z,r] of [[1.73,3.43,.17],[1.69,4.13,.148],[1.47,4.54,.112],[-1.77,5.16,.19],[-1.651,5.64,.131],[-1.65,6.17,.11],[1.79,10.44,.23],[1.87,13.11,.15],[-1.47,15.25,.27]])pot(x,z,r);
// Feathered planes approximate scattering in the sunlit gaps between balconies.
for(const [x,z,w] of [[-.56,7.43,2.62],[-1.1,7.54,.71],[-.26,7.38,2.15],[-.74,7.56,1.58],[.02,12.27,2.46],[-.44,15.4,1.88]]){
 quad('mist',[[x+1.24-w/2,11,z+5.17],[x+1.24+w/2,11,z+5.17],[x+w/2,.01,z],[x-w/2,.01,z]],white);
}
// Tile-backed notices on the bath house, mailboxes and junction boxes.
for(const z of [6.61,8.47]){
 block(-2.243,1.534,z,.094,1.51,.916,wood);
 side(-1,2.192,1.534,z,.84,1.424,2);
 label(z<7?1:4,-2.176,1.549,z-.232,.271,1.294,PI/2);
 panel('shopglass',-2.177,1.697,z+.16,.456,.852,ivory,PI/2,uv(8));
 for(let j=0;j<6;j++)block(-2.171,.983+j*.041,z+.149,.008,.016,.398-rand()*.139,iron);
}
for(const [s,z,h] of [[1,5.57,1.65],[1,10.67,1.84],[-1,5.71,1.434],[-1,9.62,2]]){
 block(s*2.102,h,z,.233,.488,.374,steel);
 block(s*1.968,h,z,.047,.442,.348,zinc);
 for(let i=0;i<6;i++)block(s*1.931,h-.146+i*.027,z,.024,.011,.189,iron);
 for(let i of [-1,1])pipe([s*2.135,h+.19,z+.073*i],[s*2.135,4.96,z+.073*i],.024,steel);
}
for(const [x,z] of [[-.95,4.5],[-1.43,6.15],[1.15,10.6],[.5,7.8],[-.16,9.1]]){
 for(let i=0;i<12;i++){
  const X=x+rand()*.68,Z=z+rand()*.61,w=.021+.048*rand();
  const c=mul(ochre,.14+rand()*.36);
  quad('metal',[[X,.005,Z-w],[X+w*.44,.011,Z],[X+w*.34,.006,Z+w],[X-w*.42,.007,Z]],c,[0,1,0]);
 }
}
// Dust lit by the gap in the eaves.
for(let j=0;j<105;j++){
 const x=rand()*2.06-1.54,y=rand()*5.1,z=rand()*6+4.27;
 const w=.001+rand()*.008;
 panel('bulbs',x,y,z,w,w*1.5,mul(ivory,rand()*.57+.29));
}
for(const [name,g] of meshes)save(name,g.verts,g.indices);
