const vm=require('node:vm'), fs=require('node:fs'), assert=require('node:assert/strict');
let now=0, finish, result;
const noop=()=>{};
const ctx={window:null,devicePixelRatio:2,innerWidth:800,innerHeight:600,navigator:{},screen:{},location:{search:''},URLSearchParams,TextEncoder,
performance:{now:()=>now},fgeSwitches:{telemetry:'test'},document:{hidden:false,addEventListener:noop},addEventListener:noop,requestAnimationFrame:noop,
setTimeout:(fn,ms)=>{if(ms===30000)finish=fn},setInterval:noop,fetch:()=>new Promise(noop),fgeStats:{cpu:noop,lag:noop},fgeGl:{getExtension:()=>null,drawArraysInstanced:noop,TRIANGLES:4},fgeInitWebGl2:noop};
ctx.window=ctx;
vm.runInNewContext(fs.readFileSync('engine_web/js/fge-telemetry.js','utf8').replace('  var runKeys =','  window.measure = measureFor; var runKeys ='),ctx);
ctx.fgeInitWebGl2();
ctx.measure(30,true,r=>result=r);
for(let i=0;i<1058;++i) {
 ctx.fgeGl.drawArraysInstanced(4,0,6,7);
 now+=10;ctx.fgeStats.cpu(10); now+=i===700?67:10;ctx.fgeStats.lag(0);
}
finish();
assert.equal(result.cpuFrames,1058);
assert.equal(result.waitMs.frames,1058);
assert.equal(result.spikes.length,1);
assert.equal(result.spikes[0].rows.length,5);
assert.equal(result.spikes[0].rows[2][3],67);
assert.equal(result.triangles.median,14);
assert.equal(result.instances.median,7);
assert.equal(result.gpuMs,null);
console.log('ok');
