load("brush.star","stamp")
load("bough.star","tree","branches","lantern","petals","glow","bounce")
load("lake.star","lake","ripple")
load("portrait.star","hair","robe","skin","fringe","silk")

book = px.parts("festival.parts.json")
backdrop = lake()

tree(backdrop)

def draw(t):
    t = t % 1.0
    c = [row[:] for row in backdrop]
    ripple(c,t)
    branches(c,t)
    x,y,light = lantern(c,t)
    glow(c,x,t,light)
    wind = petals(t)
    for name,u,v,flip in wind:
        if u>166 and u<285 and v>30 and v<165:
            stamp(c,u,v,book.parts[name])
    hair(c,t)
    robe(c)
    skin(c)
    fringe(c,t)
    silk(c,t)
    bounce(c,x,y,light)
    state = "closed" if t in [0.25,0.275] else ("half" if t in [0.225,0.3] else "open")
    layers = [
        ("face.near."+state,218,83),
        ("face.far."+state,185,83),
        ("pin.peony",268,54),
        ("pin.plum",260,62),
        ("pin.plum",281,46),
        ("lantern.crest",x-5,y-5),
    ] + [p for p in wind if p[1]<=166 or p[1]>=285 or p[2]<=30 or p[2]>=165]
    return book.frame(352,198,layers,base=["".join(row) for row in c])

frames = {"f"+str(i): draw(i/40.0) for i in range(40)}
px.write_json("festival.sprite.json", {
    "version":1,"title":"花宵の渡し","entityId":"festival.sprites",
    "legend":book.legend,
    "sprites":{"festival":{"kind":"background","anchor":{"x":0,"y":0},"frames":frames,
        "clips":{"idle":{"frames":frames.keys(),"fps":10}}}},
})
