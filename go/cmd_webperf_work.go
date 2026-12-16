package main

// Chrome の計測ページ内だけに入れる。control と drop は同じラッパーを通す。
// 通常の export と web-perf には分岐も計測コードも入れない。
const webGLWorkHook = `;(function(mode){
const G=globalThis.WebGL2RenderingContext?.prototype;
const result=window.__fgeGLWork={mode,calls:{},redundant:{},draws:0,dropped:0,bufferUploadBytes:0,bufferDataBytes:0,textureSourceBytes:0,otherTextureSources:0};
if(!G)return;
const states=new WeakMap();
const tracked=new Set(['useProgram','activeTexture','viewport','enable','disable','depthMask','depthFunc','blendFunc','bindVertexArray','bindSampler','bindBuffer','bindFramebuffer','bindTexture']);
function repeated(gl,key,a){
 let state=states.get(gl);
 if(!state){state=new Map();states.set(gl,state)}
 if(key==='enable'||key==='disable'){const cap=a[0];a=[key];key='cap:'+cap}
 else if(key==='bindSampler'){key+=':'+a[0]}
 else if(key==='bindTexture'){key+=':'+state.get('activeTexture')?.[0]+':'+a[0]}
 else if(key==='bindBuffer'){if(a[0]===gl.ELEMENT_ARRAY_BUFFER)return false;key+=':'+a[0]}
 else if(key==='bindFramebuffer'){
   if(a[0]!==gl.FRAMEBUFFER){state.delete(key);return false}
 }
 const old=state.get(key);state.set(key,a);
 return old&&old.length===a.length&&a.every((v,i)=>v===old[i]);
}
function bytes(data,offset,length){
 const unit=data?.BYTES_PER_ELEMENT||1;
 return length?length*unit:Math.max(0,(data?.byteLength||0)-(offset||0)*unit);
}
for(const key of Object.getOwnPropertyNames(G)){
 const fn=Object.getOwnPropertyDescriptor(G,key)?.value;
 if(typeof fn!=='function'||key==='constructor')continue;
 const draw=/^draw(Arrays|Elements|RangeElements)/.test(key);
 const skip=draw||tracked.has(key)||/^(uniform[1-4M]|vertexAttrib[IP0-9]|vertexAttribPointer|enableVertexAttribArray|disableVertexAttribArray|bufferSubData|texSubImage2D|clear$|clearColor|clearDepth|scissor|blend|cullFace|frontFace|colorMask|polygonOffset|blitFramebuffer)/.test(key);
 if(mode!=='count'&&!skip)continue;
 G[key]=function(...a){
  if(window.__fgePerfCpu.on){
   if(draw)result.draws++;
   if(mode==='count'){
    result.calls[key]=(result.calls[key]||0)+1;
    if(tracked.has(key)&&repeated(this,key,a))result.redundant[key]=(result.redundant[key]||0)+1;
    if(/^delete|^blendFuncSeparate/.test(key))states.delete(this);
    if(key==='texSubImage2D'){const v=a[8];if(ArrayBuffer.isView(v))result.textureSourceBytes+=bytes(v,a[9],0);else result.otherTextureSources++}
    if(key==='bufferSubData')result.bufferUploadBytes+=bytes(a[2],a[3],a[4]);
    if(key==='bufferData'){
     const n=bytes(a[1],a[3],a[4]);
     result.bufferDataBytes+=typeof a[1]==='number'?a[1]:n;
     result.bufferUploadBytes+=n;
    }
   }else if(mode==='drop-issue'||(draw&&mode==='drop-draw')){result.dropped++;return}
  }
  return fn.apply(this,a);
 };
}
})`
