"""Run from repository root. Input files and evaluation protocol in docs/plugin-selection.md."""
from pathlib import Path
import json, math, sys, collections, re, io
D = Path(sys.argv[1]) if len(sys.argv)>1 else Path('bench/plugin-selection')
data = Path('go/internal/plugins/testdata')
rows = [line.split('\t') for f in ('selection','scenarios','paraphrase','unseen')
                                for line in (data/(f+'.tsv')).read_text().splitlines()]
docs = [json.loads(f.read_text()) for f in sorted(Path('plugins').glob('*/plugin.json'),key=str)]
names = [d['name'] for d in docs]
base = {d['name']:d['name']+' '+d['summary'] for d in docs}
groups = [g.split() for g in (
    'novel-stage conversation auto-skip backlog message-page portraits rig2d backdrop',
    'platformer-body action-input action-graph third-person vitals hit-stop',
    'tactical-rpg-kit tactical-ai turn-gauge utility-ai influence-map stat-growth',
    'roguelike-kit rpg2d-kit grid-ray grid-pick grid-move surface-reaction',
    'daylight mesh-motion water-surface profile-mesh spline-sweep population',
    'save save-slots action-history trade netplay-server netplay-core',
    'scene-focus presentation-kit')]
assert sorted(sum(groups,[])) == sorted(names)
related=json.loads(Path('plugins/related.json').read_text())
edges={d['name']:set(d['requires']+[r['name'] for r in related.get(d['name'],[])]) for d in docs}
api=base.copy()
if (D/'ast').exists():
    owners={str(Path(*f.parts[3:])):f.parts[1] for f in Path('plugins').glob('*/src/Plugin/**/*.flix')}
    for line in (D/'ast/build/refactor/spans-resolved.decl.tsv').read_text().splitlines():
        a=line.split('\t')
        if len(a)>8 and a[1].startswith('src/Plugin/') and 'pub' in a[8].split():
            api[owners[a[1][4:]]]+=' '+a[6].split('.')[-1]
    (D/'symbols.json').write_text(json.dumps({k:api[k][len(base[k]):] for k in api},indent=2))
else:
    for k,suffix in json.loads((D/'symbols.json').read_text()).items():api[k]+=suffix
print('API',sum(api[k]!=base[k] for k in names))
def grams(t):
    g=set();prev=''
    for c in t.lower():
        if not (c.isalpha() or c.isdecimal()):prev='';continue
        g.update([c,prev+c]);prev=c
    return g
def index(text):
    sets={k:grams(v) for k,v in text.items()}
    freq=collections.Counter(w for s in sets.values() for w in s)
    weights={w:math.log((1+len(sets))/(1+n))*(.12 if len(w)==1 else 1) for w,n in freq.items()}
    return lambda q:{k:sum(weights[t] for t in sorted(s & grams(q))) for k,s in sets.items()}
literal=index(base);symbols=index(api)
if (D/'vectors').exists():
    vectors=[json.loads(l) for l in (D/'vectors').read_text().splitlines()]
    texts=(D/'texts').read_text().splitlines()
    assert texts==[d['summary'] for d in docs]+[q for row in rows for q in row[1:]]
    vec=dict(zip(texts,vectors,strict=True))
    embeddings={}
else:
    embeddings=json.loads((D/'embedding.json').read_text())
def rank(s):return sorted(s,key=s.get,reverse=True)
def fuse(*lists):
    return rank({k:sum(1/(5+l.index(k)) for l in lists if k in l) for k in names})
def methods(q):
    s=literal(q);l=rank(s)
    if q not in embeddings: embeddings[q]=rank({k:sum(a*b for a,b in zip(vec[q],v)) for k,v in zip(names,vectors)})
    e=embeddings[q]
    branches=sorted(groups,key=lambda g:sum(sorted((s[k] for k in g),reverse=True)[:2]),reverse=True)
    tree=[k for k in l if k in sum(branches[:2],[])]
    graph=[k for k in l if k in tree or any(k in edges[j] for j in tree[:3])]
    return dict(text=l,embedding=e,tree=tree,graph=graph,ast=fuse(graph,rank(symbols(q))),fusion=fuse(l,e))
def read(f):
    return {int(a):b for a,*b in (s.split() for s in (D/f).read_text().splitlines())}
def merge(lists):
    return list(dict.fromkeys(k for r in range(40) for l in lists for k in l[r:r+1]))
pred=collections.defaultdict(list)
with io.StringIO() as f:
    for i,(_, *qs) in enumerate(rows,1):
        ms=list(map(methods,qs))
        for method in ms[0]:
            pred[method].append(merge([m[method] for m in ms])[:len(qs)])
        print(i,*[q+' ['+' '.join(m['fusion'][:4])+']' for q,m in zip(qs,ms)],sep='\t',file=f)
    short=f.getvalue()
    if len(sys.argv)>1: (D/'short').write_text(short)
if (D/'vectors').exists(): (D/'embedding.json').write_text(json.dumps(embeddings,ensure_ascii=False,indent=1))
for file in ['direct','hybrid']:
    if (D/file).exists():
        answers=read(file)
        pred[file]=[answers[i] for i in range(1,len(rows)+1)]
if 'hybrid' in pred:
    for line,picks in zip(short.splitlines(),pred['hybrid'],strict=True):
        for group,pick in zip(re.findall(r'\[(.*?)\]',line),picks,strict=True):
            assert pick in group.split(), (pick,group)
if (D/'routes').exists():
    routes=read('routes')
    for expand in (False,True):
        for i,(target,*qs) in enumerate(rows,1):
            possible=[]
            for q,route,goal in zip(qs,routes[i],target.split(),strict=True):
                candidates=set().union(*(groups[int(c)] for c in route))
                if expand:
                    candidates.update(set().union(*(edges[k] for k in candidates)))
                if goal in candidates:possible.append(goal)
            pred['graph ceiling' if expand else 'tree ceiling'].append(possible)
for m,outputs in pred.items():
    hits=[];exact=[]
    for (target,*qs),answer in zip(rows,outputs):
        need=set(target.split());assert (m.endswith('ceiling') or len(answer)==len(need)) and set(answer)<=set(names),(m,answer,need)
        hits.append(len(need.intersection(answer)));exact.append(need==set(answer))

    print(m,'single',sum(exact[:40]),'compound',sum(exact[40:48]),sum(exact[48:56]),sum(exact[56:]),'hits',sum(hits[40:]),'score',round(50*sum(exact[40:])/28+30*sum(hits[40:])/78+20*sum(exact[:40])/40,2))
