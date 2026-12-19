load("spirit.star","fish","reflection")
load("keeper.star","keeper")
load("pier.star","pier")
load("draw.star","colors","rows")
load("night.star","sky","lake")

legend = {}
for keys,values in colors.items():
    for i,value in enumerate(values.split()):
        legend[keys[i]] = "#"+value

def layer(frames,x,y,fps=8):
    names = ["f"+str(i) for i in range(len(frames))]
    return {
        "anchor":{"x":0,"y":0},
        "note":"x="+str(x)+", y="+str(y),
        "frames":{name:rows(c) for name,c in zip(names,frames)},
        "clips":{"idle":{"frames":names,"fps":fps}},
    }

layers = {
    "night": layer([sky()],0,0),
    "waves": layer([lake(i/12.0) for i in range(12)],0,182,6),
    "gleam": layer([reflection(i/24.0) for i in range(24)],233,196,6),
    "pier": layer([pier()],0,0),
    "keeper": layer([keeper(i/16.0) for i in range(16)],127,157),
    "fish": layer([fish(i/48.0) for i in range(48)],246,120,12),
}
layers["petal"] = {
    "anchor":{"x":0,"y":0}, "note":"x=0, y=0",
    "frames":{"a":[".ss","rp."],"b":[".s.","r.."],"c":["prr","..."],"d":["sp.","..r"]},
    "clips":{"idle":{"frames":["a","b","c","d"],"fps":6}},
}
for name,sprite in layers.items():
    sprite["kind"] = "character" if name in ["keeper","fish"] else ("background" if name in ["night","pier"] else "vfx")
px.write_json("tide.sprite.json", {
    "version":1, "title":"潮灯り", "entityId":"tide.sprites",
    "palette":{v:v for v in legend.values()}, "legend":legend, "sprites":layers,
})
px.write_json("tide.colorgate.json", {
    "version":2,"default":"tide",
    "styles":{"tide":{"label":"潮灯りの色票外","colors":{v:v for v in legend.values()},"fidelity":0.9}},
    "files":{},
})
