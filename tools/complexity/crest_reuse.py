"""Local diagnostic copy for Crest WebGL2. Never modify the served build."""
import json
from pathlib import Path
import sys
from wasm_calls import instrument

PATTERN = r'(SceneList|InstanceValues|MultiMeshPlan|ScenePlan.Reuse|IdentityCache|MeshTable|ContentMatch)\.Def\$[a-zA-Z0-9_]+::staticApply$'


def prepare(src,dest):
    src=src.resolve()
    if dest.resolve().is_relative_to(src):
        raise ValueError('use a new directory outside the build')
    runtime='wasm-gc-runtime.js'
    js=(src/runtime).read_text()
    old='const compilationPromise = compileModule(src, isNodeJs);'
    inst='const instance = await WebAssembly.instantiate(module, importObj);'
    if js.count(old)!=1 or inst not in js:
        raise ValueError('unexpected TeaVM runtime')
    js=js.replace(old,'const compilationPromise = WebAssembly.compileStreaming(fetch("count.wasm"), {builtins:["js-string"]});')
    js=js.replace(inst,inst+'\n    window.probeExports=instance.exports;')
    wasm=instrument(src,PATTERN)
    dest.mkdir(parents=True,exist_ok=False)
    for f in src.iterdir():
        if f.name!=runtime:
            (dest/f.name).symlink_to(f)
    (dest/'count.wasm').write_bytes(wasm)
    (dest/runtime).write_text(Path(__file__).with_name('frame_reuse.js').read_text()+js)


def summarize(path):
    report=json.loads(path.read_text())
    page=report['page']
    t=page['totals']
    n=t['frames']
    if n!=report['raf']['cpuFrames'] or n<2 or t.get('unaligned') or t.get('otherUpload') or t.get('shortUpload'):
        raise ValueError('unexpected frame count or upload layout')
    calls=page['calls']
    def count(mod,fn):
        return calls.get(f'Render3d.{mod}.Def${fn}::staticApply',0)
    def iv(fn):
        return count('InstanceValues',fn)
    def rows(fn):
        return count('SceneList',fn)
    def percent(same,total):
        return round(100*same/total,3) if total else None
    return dict(run=path.name,frames=n,rows=rows('putRow')/n,materials=rows('putMaterialRow')/n,
                lookups=rows('bindingOf')/n,newBinding=rows('newBinding')/n,compileRow=rows('compileRow')/n,
                multi=iv('numberMultiMesh')/n,packedOrCopied=iv('packOrCarry')/n,
                bypassPct=percent(iv('numberMultiMesh')-iv('packOrCarry'),iv('numberMultiMesh')),
                blocks=iv('packBlock')/n,packedBlocks=iv('packMultiFrom')/n,
                copiedPct=percent(iv('packBlock')-iv('packMultiFrom'),iv('packBlock')),
                drawPct=percent(t['drawSame'],t['draw']),uniformPct=percent(t['uniformSame'],t['uniform']),
                uploadedRows=t['rows']/n,knownRows=t['knownRows'],sameRows=t.get('sameRows',0),
                sameRowPct=percent(t.get('sameRows',0),t['knownRows']))


if __name__=='__main__':
    if sys.argv[1]=='prepare':
        prepare(Path(sys.argv[2]),Path(sys.argv[3]))
    else:
        for filename in sys.argv[1:]:
            print(json.dumps(summarize(Path(filename))))
