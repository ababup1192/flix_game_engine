const fs = require("node:fs");
const vm = require("node:vm");
const assert = require("node:assert/strict");
const source = fs.readFileSync("engine_web/js/fge-web.js", "utf8");
const code = source.slice(source.indexOf("var fgeBootAudioPacks"), source.indexOf("function fgeAddSound("));
const packs = {}, fetches = [], decodes = [];
const ctx = {
  fgeBundle: { audioPacks: packs },
  fgeFetchBytes: async path => {
    fetches.push(path);
    return new Uint8Array([...Buffer.from(path.endsWith("-99.pack") ? "FGEAUD00" : "FGEAUD01"), 1, 2, 3, 4, 5, 6]);
  },
  fgeFetchAsset: async path => new Uint8Array([77]),
  fgeAudio: {ctx: {decodeAudioData: async buf => {
    const data = Array.from(new Uint8Array(structuredClone(buf, {transfer:[buf]})));
    decodes.push(data);
    if (data[0] === 5) throw Error("unsupported");
    return data;
  }}}
};
vm.runInNewContext(code, ctx);
const play = (path, signal) => ctx.fgeDecodeSound({path}, signal);
const entry = {path:"audio.pack",offset:8,length:2};
async function test() {
  packs.a = entry;
  packs.b = {...entry,offset:10};
  packs.c = {...entry,offset:12,fallback:{...entry,path:"audio-fallback.pack"}};
  assert.deepEqual(await Promise.all([play("a"),play("b"),play("a")]), [[1,2],[3,4],[1,2]]);
  assert.equal(decodes.length,2);
  assert.deepEqual(fetches,["assets/audio.pack"]);
  assert.deepEqual(await play("c"),[1,2]);
  assert.deepEqual(fetches,["assets/audio.pack","assets/audio-fallback.pack"]);
  for (const invalid of [{offset:13},{offset:7},{path:"audio-99.pack"},{length:0},{offset:-1},{length:1.2},{path:"../audio.pack"}]) {
    packs.bad = {...entry,...invalid};
    await assert.rejects(play("bad",new AbortController().signal), /パック/);
  }
  await assert.rejects(play("build/licensed-audio/missing.wav"), /パック/);
  assert.deepEqual(await play("normal.wav"),[77]);
  packs.deferred = {...entry,path:"audio-1.pack"};
  const controller = new AbortController();
  const cancelled = play("deferred",controller.signal);
  controller.abort();
  await assert.rejects(cancelled,/中止/);
  assert.deepEqual(await play("deferred",new AbortController().signal),[1,2]);
  assert.equal(fetches.filter(x=>x==="assets/audio-1.pack").length,2);
}
test().catch(err=>{console.error(err);process.exitCode=1});
