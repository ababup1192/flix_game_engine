// Metres, +Z forward. The same indexed meshes and route seeds feed all players.
import {meshes,rgb,mul,add,quad,flat,panel,box,ring,save} from './geometry.mjs';
import assert from 'node:assert/strict';
import {simulate} from './crowd.mjs';
let seed=0xc17f;

const random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
const pick=a=>a[Math.floor(random()*a.length)];
const {PI,cos,sin,hypot,atan2}=Math;
const [black,iron,slate,concrete,ivory,blue,cyan,pink,orange,red,mint,amber]=
 [0x080d1c,0x182235,0x354663,0x798ca7,0xe9f7ff,0x4786ff,0x36eeff,0xff2c77,0xff652e,0xff1729,0x39ffb4,0xffc16a].map(rgb);
const accents=[amber,concrete,ivory,slate];
const paths=new Map();
const bay=i=>[(i%2)*.5+.007,(i>>1)*.5+.006,(i%2)*.5+.493,(i>>1)*.5+.494];
const tile=i=>{
 const start=[0,.25,.5,.726], end=[.25,.5,.716,1],row=Math.floor(i/4);
 return [(i%4+.017)/4,start[row]+.006,(i%4+.983)/4,end[row]-.006];
};
const sign=(i,x,y,z,w,h,a=0)=>panel('signs',x,y,z,w,h,[1,1,1],a,tile(i));
const fascia=(i,x,y,z,w,h,a=0)=>panel('fascia',x,y,z,w,h,ivory,a,[.006,(i+.023)/12,.994,(i+.977)/12]);
// The square and two eight-way crossing diagonals. Vehicles stop outside the outer stripes.
flat('ground',0,0,34,540,270,[1,1,1],0,[0,0,36,20]);
function zebra(x,z,length,width,angle,y){
 for(let i=-length/2+.36;i<length/2;i+=1.12){
  const center=[x+i*cos(angle),y,z+i*sin(angle)];
  for(let m=-2;m<=2;m++){
   const dx=width*m/5;
   // Keep the diagonals from painting a second set of stripes onto the perimeter.
   if(x===0&&z===0&&(Math.max(Math.abs(center[0]-dx*sin(angle)),Math.abs(center[2]+dx*cos(angle)))>8.95 || (angle<0&&Math.abs(i)<3)))continue;
   if(x!==0 && Math.abs(i)>9)continue;
   flat('alloy',center[0]-dx*sin(angle),y,center[2]+dx*cos(angle),.61,width/5+.003,mul(ivory,.28+.077*random()),angle);
  }
 }
}
for(const s of [-1,1]){
 zebra(0,s*12,30.5,5.55,0,.016);
 zebra(s*12,0,30.5,5.55,PI/2,.022);
 zebra(0,0,38.6,5.8,s*PI/4,s>0?.035:.029);
 for(const q of [-1,1]){
  box('blocks',s*55.25,.025,q*55.25,79.6,.16,79.6,concrete);
  // Recess the four corners to open out the plaza.
  for(let i=0;i<15;i++){
   const a=16.3+i*4.9;
   for(const b of [3.4,6.8,9.9]){
    flat('alloy',q*b,.015,s*a,.107,2.35,concrete);
    flat('alloy',s*a,.015,q*b,2.35,.107,concrete);
   }
  }
 }
 for(const axis of [0,1]){
  flat('alloy',axis?s*16:0,.02,axis?0:s*16,axis?.23:20,axis?20:.23,mul(ivory,.45));
  flat('alloy',axis?s*55:0,.018,axis?0:s*55,axis?76:.13,axis?.13:76,amber);
 }
}
// Building massing, office bays and occupiable ground floors.
function tower(x,z,w,d,H,theme,board){
 const front=z-d/2,side=Math.sign(x),edge=x-side*w/2;
 box('blocks',x,H/2,z,w,H,d,pick([iron,black,slate,iron]));
 box('alloy',x,H+.55,z,.6*w,1.1,.7*d,iron);
 box('glow',x,H+1.22,z,.18,.23,.19,red);
 for(let y=5;y<H-1;y+=2.42){
   panel('alloy',x,y-1,front-.08,w,.18,slate);
   panel('alloy',edge-side*.08,y-1,z,d,.17,slate,-side*PI/2);
   for(let j=-w/2+.89;j<w/2-.4;j+=1.51){
     const color=mul(pick([ivory,theme,blue,amber]),random()<.37?.12+.6*random():.015);
     panel('glow',x+j,y,front-.055,1.25,1.34,[color,color,mul(color,.45),mul(color,.43)]);
   }
   for(let j=-d/2+.95;j<d/2-.3;j+=1.85)if(random()<.56)
    panel('glow',edge-side*.04,y,z+j,1.49,1.16,mul(pick([theme,ivory,amber]),random()*.48),-side*PI/2);
 }
 if(front>15 && front<65){
  const retail=8+board%4;
  for(let m=0;m<2;m++){
   const cx=x+(m-.5)*w*.49;
   sign(8+(retail+m)%4,cx,2.63,front-.205,w*.487,5.22);
   for(let j=-2;j<=2;j++)box('alloy',cx+j*w*.107,2.4,front-.33,.09,4.78,.26,iron);
  }
  for(let y of [4.21,5.39])box('alloy',x,y,front-.61,w,.146,1.22,slate);
  panel('glow',x,4.05,front-.98,w,.039,amber);
  // One facade treatment per property, scaled to roughly 3 m per floor.
  for(let y=5.42;y<H-.3;y+=15.5){
   const h=Math.min(H-y,15.5);
   const kind=board===7||board===2?0:board===6?1:2;
   const uv=bay(kind);
   uv[1]=uv[3]-(uv[3]-uv[1])*h/15.5;
   panel('facade',x,y+h/2,front-.25,w,h,mul(ivory,.72),0,uv);
   for(let n=0;n<=8;n++){
    const X=x+w*(n/8-.5);
    box('alloy',X,y+h/2,front-.42,board===7?.195:.084,h,.39,board===7?concrete:iron);
   }
   for(let m=0;m<h;m+=3.1)box('alloy',x,y+m,front-.46,w,.123,.59,slate);
  }
  if(board===2||board===4||(board===7&&x<0)){
   const center=x+side*w*.11, width=w*.81,height=9.26+(board%3)*1.25;
   box('alloy',center,6.3+height/2,front-.85,width+.48,height+.52,.94,black);
   sign(board,center,6.3+height/2,front-1.34,width,height);
   for(let j=-1;j<=1;j++)box('glow',center+j*width*.4,6.12,front-1.35,.82,.067,.13,ivory);
  }

  if((board===6&&x<0)||(board===3&&x>36)){
   const floor=board===3?21.6:15.42;
   box('alloy',x,floor,front-.74,w,2.14,1.01,iron);
   fascia(board===3?3:9,x-1.95,floor,front-1.26,w*.649,1.76);
   if(board===6){
    for(let j=0;j<16;j++)box('blocks',x-w*.485+j*w*.064,10.3,front-.65,.38,7.94,.63,concrete);
    fascia(7,x-1.97,5.3,front-1.25,w*.645,1.39);
   }
  }
 }
 if(Math.abs(edge)<36 && z>9){
  const a=-side*PI/2;
  for(let y=10;y<32;y+=10){
   panel('facade',edge-side*.29,y,z,d*.996,9.98,mul(ivory,.68),a,bay(1+board%2));
   for(let i=0;i<6;i++)box('alloy',edge-side*.41,y,z-d*.5+i*d/6,.35,10,.09,slate);
  }
  sign(8+board%4,edge-side*.2,2.56,z,d*.99,5.02,a);

  if(z>48&&board%2)sign((board+3)%8,edge-side*.71,10.73,z+1.94,d*.62,9.5,a);
 }
}
for(let j=0;j<48;j++){
 let x=(random()-.5)*210,z=72+random()*98; if(Math.abs(x)<21)x+=Math.sign(x)*23;
 tower(x,z,7+random()*12,8+random()*12,21+random()*56,pick(accents),j%8);
}
for(const s of [-1,1]){
 for(let j=0;j<5;j++)tower(s*(34+j*17),34+(j%3)*1.7,16.5,17,24+random()*27,pick(accents),(s>0?[3,7,4,5,0]:[6,2,5,4,1])[j]);
 for(let j=0;j<4;j++)tower(s*(19+random()*2),43+j*15,13.5,14,28+random()*27,pick(accents),(j*3+(s>0?6:3))%8);
 for(let j=0;j<4;j++)tower(s*(35+j*15),-17,14.8,12.8,23+random()*35,pick(accents),j);
}
// Curved corner screens over storefronts. Each segment has a continuous atlas UV.
function corner(side,id,x,z,radius){
 const theta=side>0?-PI/4:PI/4;
 const N=48;
 for(let j=0;j<N;j++){
  const a=theta-.94+1.88*(j+.5)/N,w=2*radius*Math.tan(.94/N);
  const at=(d,h)=>[x+sin(a)*(radius+d),h,z-cos(a)*(radius+d)];
  const top=side<0?25.6:30.4;
  panel('blocks',...at(0,top/2),w+.018,top,iron,a);
  function strip(tileId,d,h,height,tint,tiles){
    const uv=tileId>15?bay(tileId-16):tile(tileId),step=(uv[2]-uv[0])*tiles/N,u=uv[0]+step*(j%(N/tiles));
    panel(tileId>15?'facade':'signs',...at(d,h),w*(1+d/radius)+.012,height,tint,a,[u,uv[1],u+step,uv[3]]);
  }
  if(side>0)strip(id,.39,14.19,11.22,[.91,.96,.99],1);
  else {
   strip(18,.22,13.34,11.75,mul(ivory,.84),1);
   if(j%2===0)panel('alloy',...at(.39,13.34),.164,11.73,concrete,a);
  }
  strip(side<0?10:11,.12,2.61,5.12,[.91,.84,.74],3);
  strip(13,.125,6.34,2.32,[.51,.51,.51],3);
  strip(18,.15,(19.3+top)/2,top-19.3,mul(ivory,.78),2);
  for(const y of [4.32,5.43,7.21,19.3,23.5]){
   panel('alloy',...at(.45,y),w*1.09,.21,iron,a);
   panel('glow',...at(.46,y+.09),w*1.09,.047,mul(ivory,.58),a);
  }
  if(j%2===0){
    panel('alloy',...at(.24,3.71),.089,7.36,slate,a);
    panel('alloy',...at(.29,(top+19.3)/2),.058,top-19.3,slate,a);
  }
  if(j%8===0)box('alloy',x+sin(a)*(radius+.42),3.58,z-cos(a)*(radius+.42),.29,7.17,.31,slate);
 }
}
corner(-1,0,-27.3,31.4,7.28);
corner(1,0,31.8,33.4,10.67);
// Glass curtain wall, mullions and the two horizontal fascia bands at the plaza.
function frontage(i,x,y,z,w,h,a=0){
 panel('alloy',x,y,z,w+.28,h+.21,iron,a);
 fascia(i,x+.04*sin(a),y,z-.04*cos(a),w,h,a);
}
frontage(0,25.3,7.9,23.34,16.84,1.29,-.43);
frontage(2,25.3,4.89,23.34,16.84,.77,-.43);
frontage(1,25.3,20.59,23.34,11.94,1.49,-.43);
frontage(6,-24,6.36,23.89,10.7,1.11,.36);
// Farther shop entrances are recessed under lit canopies on the side streets.
for(const side of [-1,1]){
 for(let i=0;i<4;i++){
  const z=35+i*9;
  const x=side*11.83;
  panel('facade',x,1.94,z,8.86,3.81,ivory,-side*PI/2,[.512,.819,.978,.984]);
  box('blocks',x,4.22,z,1.22,.81,8.97,slate);
  for(let b=-2;b<=2;b++)box('alloy',x-.13*side,2.1,z+b*2.2,.24,4.2,.13,iron);
  box('glow',x-.43*side,3.73,z,.09,.087,8.43,ivory);
 }
}
// Narrow building in the distance breaks the straight sight line.
tower(-3.85,148,14.42,13,79,ivory,1);
sign(1,-3.85,22,141.25,13.78,17);
frontage(8,-3.85,32,141.04,14,2.35);
for(const side of [-1,1]){
 for(let j=0;j<13;j++){
   const x=side*(19+j*3.21);
   ring('alloy',x,10.59,.13,.059,.94,.059,slate,6);
   for(const y of [.47,.91])box('alloy',x+side*1.605,y,10.59,3.21,.05,.05,concrete);
 }
 for(const z of [16,-16]){
   box('alloy',side*15.45,4.33,z,2.25,.62,.12,iron);
   fascia(5,side*15.45,4.33,z-.075,2.22,.58);
 }
}
// Layered crowns with lit outer leaves and a dark, irregular underside.
function tree(x,z,h){
 const bark=rgb(0x362e28);
 box('blocks',x,.24,z,2.05,.27,2.05,iron);
 ring('blocks',x,z,.26,.19,h,.098,bark,7);
 for(let i=0;i<33;i++){
   const a=random()*2*PI,r=random()*1.89;
   const u=x+r*sin(a),v=z+r*cos(a),y=h+random()*2-r*.48;
   const leaf=mul(pick([rgb(0x364b31),rgb(0x405737),rgb(0x1f402d)]),.45+.64*random());
   const size=.55+random()*.72;
   ring('glow',u,v,y-size,.06,size,size,leaf,6);
   ring('glow',u,v,y,size,size*.84,0,mul(leaf,1.48),6);
   for(let l=0;l<38;l++){
    const beta=random()*2*PI,delta=random()*1.9-.9;
    const radius=size*(1.04-.44*Math.abs(delta));
    const px=u+radius*Math.sin(beta),pz=v+radius*Math.cos(beta),py=y+size*delta;
    const tint=mul(leaf,.66+random()+delta*.51);
    const w=.09+random()*.21;
    quad('glow',[[px-w,py,pz],[px+.04,py+w,pz-.15],[px+w,py,pz],[px,py-w*.42,pz+.16]],tint);
   }
 }
}
for(const [x,z,h] of [[-33,18,4.1],[-40,18.7,5.3],[-18,26,4.16],[18,27,4.56],[35,18,4.2],[43,18,5.2],[-23,-17,5.5],[23,-18,4.93],[-17,-24,5.4],[17,-26,4.23]])tree(x,z,h);
// Sidewalks, platform lights, pedestrian and vehicle signals.
for(const s of [-1,1])for(const q of [-1,1]){
 for(let j=0;j<22;j++){
   const a=16.54+2.1*j;
   for(const [x,z,w,d] of [[a*s,q*12.95,2.08,5.03],[s*12.95,q*a,5.03,2.08]])
     box('blocks',x,.018,z,w,.16,d,mul(concrete,.59));
 }
 // Curb, drainage slots and tactile paving at the edge of the pedestrian zone.
 for(let i=0;i<23;i++){
  const a=15.97+i*1.05;
  for(const axis of [0,1]){
   const patch=(b,w,d,c)=>flat('alloy',s*(axis?b:a),.116,q*(axis?a:b),axis?d:w,axis?w:d,c);
   patch(10.55,1.027,.16,concrete);
   patch(15.34,1.035,.37,rgb(0xa78645));
   if(i%4===0)for(let n=0;n<6;n++)patch(10.69+n*.039,.43,.026,iron);
  }
 }
 const x=15.46*s,z=15.46*q;
 ring('alloy',x,z,.1,.16,5.35,.1,iron);
 box('alloy',x-s*2.28,5.36,z,4.75,.12,.12,slate);
 box('alloy',x,5.36,z-q*2.28,.12,.12,4.75,slate);
 box('alloy',x-s*4.25,5.04,z,1.72,.61,.46,black);
 box('alloy',x,5.04,z-q*4.25,.46,.61,1.72,black);
 box('alloy',x,2.88,z,.66,1.1,.6,black);
 for(let ph=0;ph<4;ph++){
  const id='signal'+ph;
  for(let i=0;i<3;i++){
   const dx=(i-1)*.52;
   const lamp=go=>(i===(go?0:2))?(go?mint:red):iron;
   panel(id,x-s*4.25+dx,5.04,z-.24,.337,.33,lamp(ph===2));
   panel(id,x-s*.24,5.04,z-q*4.25+dx,.337,.33,lamp(ph===1),PI/2);
  }
  const color=ph===0?mint:red, Y=ph===0?2.67:3.12;
  panel(id,x,Y+.13,z-.31,.095,.089,color);
  panel(id,x,Y+.027,z-.31,.105,.107,color);
  for(const dir of [-1,1]){
   panel(id,x+dir*.058,Y-.078,z-.31,.067,.135,color);
   panel(id,x+dir*.092,Y+.039,z-.31,.07,.065,color);
  }
 }
 for(let i=0;i<4;i++){
  const a=(28+i*9)*q;
  for(const [X,Z] of [[s*10.62,a],[a,s*10.62]]){
   ring('alloy',X,Z,.1,.091,6.05,.075,iron,6);
   box('glow',X,6.13,Z,.66,.23,.65,ivory);
   box('alloy',X,6.36,Z,.81,.19,.81,iron);
  }
 }
}
// A contact shadow underneath each moving object anchors it to the paving.
function shadow(k,w,d){
 for(let i=0;i<12;i++){
   const point=a=>[w*cos(a),.136,d*sin(a)];
   quad(k,[[0,.136,0],point(i*PI/6),point((i+1)*PI/6),[0,.136,0]],black,[0,1,0]);
 }
}
// Elliptical cross sections for fitted clothes, shoulders, head, and joint contours.
function profile(k,x,c,rows,n=10){
 const point=(a,[y,rx,rz,z=0])=>[x+rx*sin(a),y,z+rz*cos(a)];
 for(let j=1;j<rows.length;j++)for(let i=0;i<n;i++){
  const a=i*PI*2/n,b=(i+1)*PI*2/n,q=rows[j],p=rows[j-1];
  const dy=q[0]-p[0],dr=p[1]-q[1],len=hypot(dy,dr);
  const tint=mul(c,(.68+.21*sin(a)+.14*cos(a))*(.9+.18*dr/len));
  quad(k,[point(a,q),point(b,q),point(b,p),point(a,p)],tint,[sin(a)*dy/len,dr/len,cos(a)*dy/len]);
 }
}
function person(j){
 const k='p'+j;
 const shirt=rgb([0x683a36,0x202839,0x90765f,0xc4bdb8,0x334961,0x534963,0x303047,0x446256][j]);
 const skin=rgb([0xcb886e,0xe5ab80,0xffc79e,0xad7866][j%4]);
 const hair=rgb([0x241a23,0x62392d,0x181526,0x97664e][j%4]);
 const coat=j===1||j===6||j===3;
 shadow(k,.222,.138);
 profile(k,0,shirt,[[coat?.55:.815,coat?.249:.184,.127],[.88,.193,.131],[1.04,.172,.117],[1.28,.205,.144,.014],[1.35,.23,.124],[1.397,.217,.103],[1.45,.092,.093]]);
 profile(k,0,skin,[[1.396,.072,.064],[1.503,.069,.078],[1.54,.087,.107,.024],[1.602,.099,.112,.019],[1.687,.105,.096]]);
 profile(k,0,hair,[[1.624,.105,.122],[1.693,.113,.127],[1.734,.091,.096],[1.752,.063,.062],[1.76,0,0]]);
 profile(k,0,skin,[[1.565,.014,.014,.127],[1.592,.022,.026,.129],[1.628,.011,.009,.122]],6);
 profile(k,0,mul(shirt,.49),[[1.38,.116,.11],[1.458,.105,.106],[1.475,.09,.084]]);
 for(const side of [-1,1]){
  box(k,side*.043,1.615,.124,.031,.01,.012,iron);
  box(k,side*.098,1.597,.004,.026,.06,.035,skin);
  panel(k,side*.126,1.137,.124,.011,.476,mul(shirt,.39));
 }
 if(coat)panel(k,0,1.002,.148,.013,.81,iron);
 if(j%3===0){
  box(k,.237,.846,-.058,.128,.3,.36,rgb(0x624533));
  panel(k,.236,1.18,-.121,.026,.55,iron);
 }
 profile(k,0,hair,[[j%2===1?1.315:1.531,.094,.054,-.069],[1.592,.106,.069,-.065],[1.671,.105,.069,-.048]],8);
 if(j%3===1){
  box(k,0,1.1,-.166,.29,.38,.145,iron);
  panel(k,0,1.14,-.242,.22,.036,mul(ivory,.52));
 }
 if(j%3===2)ring(k,0,0,.53,.266,.29,.205,shirt,8,.76);
 if(j===0||j===5||j===6){
  const silk=j===6?slate:j===0?rgb(0x523744):rgb(0x9a9a91);
  ring(k,.117,0,1.26,.015,.924,.015,slate,5);
  ring(k,.117,0,1.899,.495,.188,.24,silk,10);
  ring(k,.117,0,2.087,.24,.06,.001,mul(silk,1.28),10);
 }
}
for(let j=0;j<8;j++)person(j);
for(let j=1;j<=4;j++){
 const k='limb'+j,leg=j<=2, x=(j%2?-1:1)*(leg?.114:.248);
 if(leg){
  profile(k,x,rgb(0x222737),[[-.721,.058,.067],[-.665,.071,.072],[-.544,.081,.089,-.022],[-.415,.068,.074],[-.364,.079,.084,.018],[-.22,.091,.102],[.029,.094,.123]],8);
  profile(k,x,iron,[[-.8,.071,.138,.047],[-.746,.073,.139,.046],[-.703,.062,.084]],8);
  profile(k,x,concrete,[[-.819,.072,.136,.05],[-.798,.072,.138,.05]],8);
 }else{
  profile(k,x,rgb(0x363947),[[-.483,.042,.049,.096],[-.415,.054,.066,.068],[-.286,.066,.068,.004],[-.24,.063,.071,-.018],[-.098,.068,.079],[-.014,.074,.082],[.039,.044,.057],[.05,.012,.021]],8);
  profile(k,x,rgb(0xc18e73),[[-.594,.028,.035,.15],[-.527,.035,.056,.131],[-.459,.033,.048,.095]],6);
 }
}
// Cross-sections run up from the bumper to the roof. Offset the greenhouse aft.
function vehicle(j){
 const k='car'+j,bus=j===4,taxi=j===0||j===1;
 const body=rgb([0x989894,0x23272c,0x4a5361,0x353336,0x818780][j]);
 const glass=rgb(0x162437),chrome=rgb(0x788185);
 const L=[2.26,2.3,2.1,2.36,3.22][j],W=bus?1.16:.91,h=[1.51,1.72,1.38,1.63,2.95][j];
 shadow(k,W*1.09,L*1.025);
 const loop=(y,w,back,front)=>{
   const b=w*.17;
   return [[w-b,back],[w,back+b],[w,front-b],[w-b,front],[b-w,front],[-w,front-b],[-w,back+b],[b-w,back]].map(([x,z])=>[x,y,z]);
 };
 let last=loop(.24,W*.89,-L+.09,L-.11);
 function band(y,w,rear,nose,c,luster=1){
  const row=loop(y,w,rear,nose);
  for(let i=0;i<8;i++){
   const m=(i+1)%8,dx=row[m][0]-row[i][0],dz=row[m][2]-row[i][2];
   const lower=mul(c,[.52,.67,.94,.77,.49,.52,.64,.48][i]),top=mul(lower,luster);
   quad(k,[row[i],row[m],last[m],last[i]],[top,top,lower,lower],[dz/hypot(dx,dz),.2,-dx/hypot(dx,dz)]);
  }
  last=row;
 }
 band(.39,W,-L,L,iron);
 band(.74,W,-L,L,body,1.48);
 band(.81,W*.986,-L+.018,L-.034,body,1.85);
 const belt=bus?1.29:.94;
 band(belt,W*.954,-L+.13,L-.12,body,1.36);
 const rear=bus?-L+.14:j===0||j===2?-L+.54:-L+.22,nose=bus?L-.13:L-.92;
 band(belt+.035,W*.936,rear,nose,mul(body,1.13));
 band(belt+.074,W*.94,rear,nose,iron);
 const back=rear+(bus?.036:j===2?.61:.32),front=nose-(bus?.027:j===1?.45:.68);
 band(h-.096,W*(bus?.931:.788),back,front,glass,3.2);
 band(h-.036,W*(bus?.912:.76),back+.039,front-.05,chrome);
 band(h,W*(bus?.88:.71),back+.12,front-.124,body,1.16);
 for(let i=0;i<8;i++){
   const ctr=[0,h+.047,(back+front)/2];
   quad(k,[ctr,last[i],last[(i+1)%8],ctr],body,[0,1,0]);
 }
 for(const s of [-1,1]){
  const a=s*PI/2;
  for(let i=0;i<(bus?6:2);i++){
   const z=back+(front-back)*(i+.32)/(bus?6:2);
   const side=(x,y,d)=>[s*W*x,y,z+d];
   quad(k,[side(bus?.94:.8,h-.068,-.044),side(bus?.94:.8,h-.068,.044),side(.95,belt,.054),side(.95,belt,-.054)],iron,[s,0,0]);
   panel(k,s*W,.788,z,.165,.038,chrome,a);
  }
  if(taxi||bus){
   panel(k,s*W*1.008,.688,0,L*1.86,.138,bus?rgb(0x2c6856):rgb(0x956131),a);
   panel(k,s*W*1.009,.608,0,L*1.86,.025,ivory,a);
  }
  box(k,s*W*1.05,belt+.097,nose-.22,.212,.146,.154,iron);
  for(const z of [-L*.655,L*.628]){
   const R=bus?.417:.326;
   for(let i=0;i<14;i++){
    const p=(r,j,x)=>[s*W*x,R+r*cos(j*PI/7),z+r*sin(j*PI/7)];
    quad(k,[p(R,i,.806),p(R,i+1,.806),p(R,i+1,1.038),p(R,i,1.038)],black);
    quad(k,[p(R,i,1.038),p(R,i+1,1.038),p(.61*R,i+1,1.038),p(.61*R,i,1.038)],black,[s,0,0]);
    quad(k,[p(0,i,1.038),p(.61*R,i,1.038),p(.61*R,i+1,1.038),p(0,i,1.038)],i%2?chrome:slate,[s,0,0]);
   }
  }
  box(k,s*W*.675,.715,L,.43,.133,.089,ivory);
  box(k,s*W*.675,.723,-L,.441,.155,.081,rgb(0xc41511));
  box(k,s*W*.71,.745,-L-.049,.258,.049,.022,red);
  box(k,0,.476,s*L,.381,.172,.054,mul(ivory,.61));
 }
 for(let i=0;i<4;i++)box(k,0,.568+i*.063,L+.006,.71,.038,.04,iron);
 if(taxi)box(k,0,h+.139,-.26,.51,.175,.216,mul(amber,.67));
 if(bus){
  box(k,0,h+.109,-.54,1.643,.227,2.59,slate);
  for(let j=-4;j<=4;j++)box(k,0,h+.23,j*.11-.91,1.26,.02,.043,iron);
  for(const s of [-1,1]){
   box(k,0,h-.328,s*(L-.13),1.65,.31,.13,black);
   for(let j=-6;j<=6;j++)box(k,j*.097,h-.328,s*(L-.055),.064,.101,.025,amber);
  }
 }
}
for(let j=0;j<5;j++)vehicle(j);
function route(id,row){
 if(!paths.has(id))paths.set(id,[]);
 paths.get(id).push(row);
}
function walker(x,z,X,Z,start,span){
 const a=[x,z,X-x,Z-z,atan2(X-x,Z-z),.83+random()*.28,random()*PI*2,start,span];
 route('walk',a);route('p'+Math.floor(random()*8),a);
}
// Changing the crowd seed must not change the architecture or the car models.
const crowdSeed=Number(process.env.CROSSING_SEED??0xc17f);
assert(Number.isSafeInteger(crowdSeed));
seed=crowdSeed;
console.log('seed',seed);
// Opposing streams use different halves of each stripe. Back ranks travel farther.
for(const s of [-1,1])for(const q of [-1,1]){
 for(let row=0;row<10;row++)for(let j=0;j<4;j++){
  const a=16.12+row*.86+random()*.27,b=.36+j*.666+random()*.14;
  const delay=random()*1.81+row*.19;
  const span=20+row*.38+random()*3.35, dest=24.04-row*.855+random()*.36;
  const spread=.48+random()*1.8, end=.38+random()*1.96;
  walker(s*a,q*12+s*spread,-s*dest,q*12+s*end,delay,span);
  walker(s*12-q*end,q*a,s*12-q*spread,-q*dest,delay,span);
  const d=16.88+row*.635+random()*.43,offset=(b+random()*.48)/Math.sqrt(2);
  walker(s*d-q*offset,q*d+s*offset,-s*(22.74-row*.635)-q*offset,-q*(22.74-row*.635)+s*offset,delay,23.7+row*.32+random()*.86);
 }
 for(let j=0;j<64;j++){
   // Some commuters approach the zebra, others are walking away from it.
   const horizontal=j%4!==0;
   const plaza=q>0&&horizontal&&j%3===0;
   const corridor=plaza?19.64+random()*2.8:11.03+random()*(horizontal?3.56:.41);
   const inner=17.7+random()*10.2,outer=39+random()*20.5;
   const [a,b]=random()<.54?[inner,outer]:[outer,inner];
   if(horizontal)walker(s*a,q*corridor,s*b,q*corridor,random()*5,58);
   else walker(s*corridor,q*a,s*corridor,q*b,random()*5,58);
 }
}
seed=0xcafe;
for(const axis of [0,1])for(const s of [-1,1])for(let lane=0;lane<3;lane++){
 const release=lane===0?0:.12+random()*.89;
 const gap=.23+random()*.145;
 const maxSpeed=lane===0?1:.88+random()*.16;
 for(let i=0;i<7;i++){
  const d=-s*(18.84+i*7.55+random()*.62),b=(axis?-s:s)*(1.7+lane*3.4);
  const id=lane===2&&i%4===1?4:(i%3===0&&lane===0?1:Math.floor(random()*4));
  const path=axis?[b,d,0,s*maxSpeed,s<0?PI:0]:[d,b,s*maxSpeed,0,s*PI/2];
  route('car'+id,[...path,1,0,(axis?46:32)+release+i*gap,0]);
 }
}
seed=crowdSeed^0x9e3779b9;
const begin=performance.now();
simulate(paths.get('walk'),random);
console.log('crowd generation including track write (ms)',(performance.now()-begin).toFixed(1));
const triangles=([id,m])=>m.indices.length/3*(paths.get(id)?.length??(id.startsWith('limb')?paths.get('walk').length:0));
console.log('actor triangles per full pass',Array.from(meshes).reduce((a,m)=>a+triangles(m),0));
for(const [name,g] of meshes)save(name,g.verts,g.indices);
for(const [name,list] of paths)save(name,list.flat());
console.log(paths.get('walk').length,'pedestrians,',Array.from(paths).filter(([n])=>n.startsWith('car')).reduce((a,[,p])=>a+p.length,0),'vehicles');
console.log('unique triangles',Array.from(meshes.values()).reduce((a,g)=>a+g.indices.length/3,0));
