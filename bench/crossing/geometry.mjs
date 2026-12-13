import {writeFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const {sin,cos,PI}=Math;
const rgb=h=>[16,8,0].map(s=>(((h>>s)&255)/255)**2.2);
const mul=(c,k)=>c.map(x=>x*k);
const add=(a,b)=>a.map((v,i)=>v+b[i]);
const meshes=new Map();
function quad(id,p,tint,n=[0,0,-1],uv) {
 if(!meshes.has(id))meshes.set(id,{verts:[],indices:[]});
 const g=meshes.get(id),base=g.verts.length/11;
 const stone=id==='blocks'||id==='alloy'||id==='metal';
 p.forEach(([x,y,z],j)=>{
   let c=Array.isArray(tint[0])?tint[j]:tint;
   if(z>35&&id!=='ground'){
    const haze=Math.min(.84,(z-35)*.006);
    c=add(mul(c,1-haze),mul(rgb(0x28416a),haze));
   }
   const [u,v,U,V]=uv??[0,0,1,1];
   const a=stone?(Math.abs(n[0])>.65?z:x)/3:(j===0||j===3?u:U);
   const b=stone?(n[1]>.6?z:-y)/3:(j<=1?v:V);
   g.verts.push(x,y,z,...n,...c,a,b);
 });
 g.indices.push(base,base+1,base+2,base,base+2,base+3);
}
function panel(k,x,y,z,w,h,c,angle=0,uv){
 const a=w*.5*cos(angle),b=w*.5*sin(angle);
 quad(k,[[x-a,y+h/2,z-b],[x+a,y+h/2,z+b],[x+a,y-h/2,z+b],[x-a,y-h/2,z-b]],c,[sin(angle),0,-cos(angle)],uv);
}
function flat(k,x,y,z,w,d,c,angle=0,uv){
 const a=[cos(angle)*w/2,0,sin(angle)*w/2],b=[-sin(angle)*d/2,0,cos(angle)*d/2];
 quad(k,[[-1,1],[1,1],[1,-1],[-1,-1]].map(([u,v])=>add([x,y,z],add(mul(a,u),mul(b,v)))),c,[0,1,0],uv);
}
function box(k,x,y,z,w,h,d,c){
 panel(k,x,y,z-d/2,w,h,c);
 panel(k,x,y,z+d/2,w,h,mul(c,.72),PI);
 for(const s of [-1,1])panel(k,x+s*w/2,y,z,d,h,mul(c,s===1?.83:.56),s*PI/2);
 flat(k,x,y+h/2,z,w,d,mul(c,1.09));
}
function ring(k,x,z,y,r,h,R,c,N=10,stretch=1){
 for(let i=0;i<N;i++){
  const t=i*2*PI/N,s=t+2*PI/N;
  const point=(a,b,d)=>[x+b*sin(a),d,z+b*cos(a)*stretch];
  const shade=.67-.22*cos(t)+.17*sin(t);
  quad(k,[point(t,R,y+h),point(s,R,y+h),point(s,r,y),point(t,r,y)],mul(c,shade),[sin(t),.15,cos(t)]);
 }
}
function save(name,values,ids){
 assert(values.every(Number.isFinite),name);
 const count=values.length/(ids?11:9);
 const data=Buffer.alloc((ids?2:1)*4+(values.length+(ids?.length??0))*4);
 data.writeUInt32LE(count);
 if(ids)data.writeUInt32LE(ids.length,4);
 values.forEach((v,i)=>data.writeFloatLE(v,(ids?8:4)+i*4));
 if(ids)ids.forEach((v,i)=>data.writeUInt32LE(v,8+values.length*4+i*4));
 writeFileSync('assets/'+name+(ids?'.bin':'.route'),data);
}
export {meshes,rgb,mul,add,quad,flat,panel,box,ring,save};
