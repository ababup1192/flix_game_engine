// Diagnostic copy only. Compare argument values, never infer identical pixels.
(()=>{
 const history=new Map(),samples=[],totals={}, ids=new WeakMap(), gl=WebGL2RenderingContext.prototype;
 let seq=0,prev=null,frame=null,stamp,program,vao,target,unit,tex=new Map(),start;
 const id=o=>{if(!o)return 0;if(!ids.has(o))ids.set(o,++seq);return ids.get(o)};
 const counters=()=>Object.fromEntries(Object.entries(window.probeExports||{}).filter(([k])=>k.startsWith("probe:")).map(([k,v])=>[k.slice(6),v.value]));
 const inc=(k,n=1)=>totals[k]=(totals[k]||0)+n;
 function compare(k,value){
   const i=(frame[k]??=[]).push(value)-1;
   if(!prev)return;
   inc(k);if(prev[k]?.[i]===value)inc(k+'Same');
 }
 function record(key,a){
   const t=window.__fgePerfCpu.cur.size;
   if(t!==stamp){stamp=t;prev=frame;frame={};inc('frames');if(!start)start=counters()}
   const prefix=[id(target),id(program)];
   if(key.startsWith('draw')){
    compare('draw',JSON.stringify([...prefix,id(vao),key,...a]));
   }else if(key.startsWith('uniform')){
    const data=a.slice(1).map(v=>ArrayBuffer.isView(v)?Array.from(v):v);
    compare('uniform',JSON.stringify([...prefix,id(a[0]),key,...data]));
   }else if(key==='texSubImage2D'){
    const src=a[8];
    if(!(src instanceof Float32Array)||a[6]!==6408||a[7]!==5126){inc('otherUpload');return}
    const bytes=4*a[4]*a[5]*4,off=src.byteOffset+(a[9]||0)*4;
    if(off+bytes>src.byteOffset+src.byteLength){inc('shortUpload');return}
    const dest=id(tex.get(unit));
    const key2=a.slice(0,8).join(',');
    if(samples.length<22)samples.push([dest,...a.slice(0,8)]);
    const data=new Uint8Array(src.buffer,off,bytes).slice();
    // The Crest instance stream stores 32 floats (8 RGBA32F texels) per row.
    if(a[2]%8===0&&a[4]%8===0){
     for(let j=0;j<bytes;j+=128){
      const row=j/16;
      const pos=[dest,a[1],a[2]+row%a[4],a[3]+Math.floor(row/a[4])].join('/');
      const old=history.get(pos);
      const next=data.subarray(j,j+128);
      inc('rows');
      if(old){
       inc('knownRows');
       let k=0;while(k<128&&old[k]===next[k])k++;
       if(k===128)inc('sameRows');
      }
      history.set(pos,next);
     }
    }else inc('unaligned');
    const i=(frame.upload??=[]).push({key2,data,dest})-1;
    if(!prev)return;
    const old=prev.upload?.[i];
    inc('uploads');inc('bytes',bytes);inc('texels',bytes/16);
    if(old?.key2!==key2){inc('incompatible');return}
    if(old.dest===dest)inc("sameDest");
    let same=0;
    for(let j=0;j<data.length;j+=16){
     let n=0;while(n<16&&data[j+n]===old.data[j+n])n++;
     if(n===16)same++;
    }
    inc('sameTexels',same);if(same*16===bytes)inc('sameUploads')
   }
 }
 for(const key of Object.getOwnPropertyNames(gl)){
  if(!/^(drawArrays|drawElements|drawRangeElements|uniform[1-4M]|texSubImage2D|useProgram|bindVertexArray|bindFramebuffer|activeTexture|bindTexture)/.test(key))continue;
  const fn=gl[key];
  gl[key]=function(...a){
   if(key==='useProgram')program=a[0];
   else if(key==='bindVertexArray')vao=a[0];
   else if(key==='bindFramebuffer'){if(a[0]!==this.READ_FRAMEBUFFER)target=a[1]}
   else if(key==='activeTexture')unit=a[0];
   else if(key==='bindTexture'){if(a[0]===this.TEXTURE_2D)tex.set(unit,a[1])}
   else if(window.__fgePerfCpu?.on)record(key,a);
   return fn.apply(this,a);
  }
 }
 const P=window.__fgePerfCpu;
 if(!P)return;
 let on=false,stop;
 Object.defineProperty(P,'on',{get:()=>on,set(v){on=v;if(v)start=counters();else stop=counters()}});
 window.reuseReport=()=>({samples,totals,calls:Object.fromEntries(Object.entries(stop).map(([k,v])=>[k,v-(start?.[k]||0)]).filter(([k,v])=>v))});
})();
