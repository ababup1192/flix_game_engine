// Simulate once for all renderers. One path index per person, shared by all their limbs.
// Velocities are in m/s. A fixed step and two-phase update avoid iteration-order bias.
import {writeFileSync} from 'node:fs';
import assert from 'node:assert/strict';

export function simulate(routes,random){
 const {hypot,sin,cos,min,max,atan2,PI,floor}=Math;
 const dt=1/30, count=routes.length, steps=1800;
 const data=Buffer.alloc(steps*count*16);
 const people=routes.map((a,id)=>{
  const [x,z,dx,dz,yaw,scale,phase,start,duration]=a;
  a[6]=id;
  const sidewalk=duration>45;
  const length=hypot(dx,dz), ux=dx/length, uz=dz/length;
  const begin=sidewalk?start:start+random()*1.3;
  const speed=sidewalk ? .65+random()*.84:length/(min(29-begin,duration-3+random()*4.4));
  const target=sidewalk?length:length+random()*1.66;
  return {x,z,X:x,Z:z,yaw,ux,uz,target,begin,speed,sidewalk,phase,vx:0,vz:0,
          drift:random()*2*PI,sway:random()*.43+.13,pace:5.1/scale,side:random()<.74?1:-1};
 });
 // Grid cells are larger than the look-ahead radius.
 const heads=new Int32Array(128*128), next=new Int32Array(count);
 const cell=p=>floor(p.x/2)+64+(floor(p.z/2)+64)*128;
 let lastCrossing=0, slowdowns=0;
 for(let f=0;f<steps;f++){
  const t=f*dt;
  heads.fill(-1);
  for(let i=0;i<count;i++){
   const j=cell(people[i]);
   assert(j>=0&&j<heads.length);
   next[i]=heads[j];heads[j]=i;
  }
  for(let i=0;i<count;i++){
   const p=people[i],k=cell(p);
   const along=(p.x-p.X)*p.ux+(p.z-p.Z)*p.uz;
   const cross=(p.x-p.X)*p.uz-(p.z-p.Z)*p.ux;
   const left=p.target-along,u=t-p.begin;
   const width=p.sidewalk ? .12:p.sway;
   let lateral=(width*sin(.82*u+p.drift)-cross)*1.68;
   let v=p.speed*(1+.12*sin(1.2*u+p.drift)+.056*sin(.41*u+p.phase));
   let brake=1,avoid=0;
   for(let b=k-128;b<=k+128;b+=128)for(let j=b-1;j<=b+1;j++){
    for(let m=heads[j];m>=0;m=next[m]){
     if(m===i)continue;
     const other=people[m],x=other.x-p.x,z=other.z-p.z;
     const front=x*p.ux+z*p.uz;
     if(front<-.35||front>1.87)continue;
     const side=x*p.uz-z*p.ux;
     if(Math.abs(side)>.84)continue;
     const approaching=other.vx*p.ux+other.vz*p.uz<-.15;
     const reach=approaching?1.87:1.15;
     const risk=max(0,1-Math.abs(side)/.84)*max(0,1-Math.abs(front)/reach);
     avoid+=(Math.abs(side)<.042?p.side:-Math.sign(side))*risk*1.38;
     if(front>0)brake=min(brake,1-risk*.88);
    }
   }
   if(brake<.78&&u>0&&left>.1)slowdowns++;
   v*=brake;
   if(!p.sidewalk){
    // Clear the last lane before the traffic phase, even in a tight crowd.
    v=max(v,min(3.45,left/max(.45,30.65-t)));
    if(left>.35)lastCrossing=t;
   }
   if(p.sidewalk&&left<.29){
    p.X=p.x;p.Z=p.z;
    p.ux=-p.ux;p.uz=-p.uz;
    p.begin=t+1.5+2.8*random();
    p.drift=random()*PI*2;
   }
   v=min(max(0,left*2.9),v);
   if(p.sidewalk&&u>4&&sin(p.drift+u*.39)>.964)v*=.08;
   if(t<=p.begin)v=0;
   lateral=max(-.69,min(.69,lateral+avoid))*min(1,v);
   p.nx=p.vx+.17*(p.ux*v+p.uz*lateral-p.vx);
   p.nz=p.vz+.17*(p.uz*v-p.ux*lateral-p.vz);
  }
  for(let i=0;i<count;i++){
   const p=people[i],offset=(f*count+i)*16;
   const speed=hypot(p.nx,p.nz);
   const facing=speed>.08?atan2(p.nx,p.nz):atan2(p.ux,p.uz)+.21*sin(p.drift+t*.87);
   p.yaw+=atan2(sin(facing-p.yaw),cos(facing-p.yaw))*.125;
   data.writeFloatLE(p.x,offset);
   data.writeFloatLE(p.z,offset+4);
   data.writeFloatLE(p.yaw,offset+8);
   data.writeFloatLE(sin(p.phase)*min(1,speed*.74),offset+12);
   p.x+=p.nx*dt;p.z+=p.nz*dt;p.vx=p.nx;p.vz=p.nz;
   p.phase+=speed*p.pace*dt;
  }
 }
 assert(lastCrossing<31,'pedestrians left in crossing');
 console.log('last arrival',lastCrossing.toFixed(2),'s, braking samples',slowdowns);
 writeFileSync('assets/walk.track',data);
}
