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
    px.stage(c,"lake.tree")
    ripple(c,t)
    px.stage(c,"ripple")
    branches(c,t)
    px.stage(c,"branches")
    x,y,light = lantern(c,t)
    px.stage(c,"lantern")
    glow(c,x,t,light)
    px.stage(c,"glow")
    wind = petals(t)
    for name,u,v,flip in wind:
        if u>166 and u<285 and v>30 and v<165:
            stamp(c,u,v,book.parts[name])
    px.stage(c,"petals")
    hair(c,t)
    px.stage(c,"hair")
    robe(c,t)
    px.stage(c,"robe")
    skin(c)
    px.stage(c,"skin")
    fringe(c,t)
    px.stage(c,"fringe")
    silk(c,t)
    px.stage(c,"silk")
    bounce(c,x,y,light)
    px.stage(c,"bounce")
    state = "closed" if t in [0.25,0.275] else ("half" if t in [0.225,0.3] else "open")
    layers = [
        ("face.near."+state,218,83),
        ("face.far."+state,185,83),
        ("pin.peony",268,54),
        ("pin.plum",260,62),
        ("pin.plum",281,46),
        ("lantern.crest",x-5,y-5),
    ] + [p for p in wind if p[1]<=166 or p[1]>=285 or p[2]<=30 or p[2]>=165]
    return book.frame(352,198,layers,base=c)

frames = {"f"+str(i): draw(i/40.0) for i in range(40)}
px.write_json("festival.sprite.json", {
    "version":1,"title":"花宵の渡し","entityId":"festival.sprites",
    "legend":book.legend,
    "sprites":{"festival":{"kind":"background","anchor":{"x":0,"y":0},"frames":frames,
        "clips":{"idle":{"frames":frames.keys(),"fps":10}}}},
})
