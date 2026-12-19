"""Build a standalone review page from the engine's own PNG atlases."""
import argparse
import base64
import hashlib
import json
import shutil
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "build" / "px-eval"
FGE = ROOT / "bin" / "fge"
CASES = [
    ("A", "runner", "走りのリズムと接地", "f0"),
    ("B", "chest", "蓋の重みと光の広がり", "f24"),
    ("C", "festival", "表情、髪と風の動き", "f0"),
]


def render(label, name, focus, still):
    work = OUT / name
    work.mkdir(exist_ok=True, parents=True)
    src = HERE.parent / "hanayoi"
    if name == "festival":
        for path in [*src.glob("*.star"), src / "festival.parts.json"]:
            shutil.copyfile(path, work / path.name)
    else:
        for path in (src / "brush.star", HERE / (name + ".px.star"), HERE / (name + ".parts.json")):
            shutil.copyfile(path, work / path.name)

    def px(*args):
        data = subprocess.check_output([FGE, "px", *args, "--json"], cwd=work)
        return json.loads(data)

    subprocess.run([FGE, "px", "gen", name + ".px.star"], cwd=work, check=True)
    sprite = name + ".sprite.json"
    doc = json.loads((work / sprite).read_text(encoding="utf-8"))
    entry = px("atlas", sprite)["sprites"][0]
    meta = json.loads((work / entry["json"]).read_text(encoding="utf-8"))
    clip = meta["clips"]["idle"]
    seq = [meta["frames"][key] for key in clip["frames"]]
    if any(("f" + str(i)) != key for i, key in enumerate(clip["frames"])):
        raise ValueError("The review's frame numbers must match the original names")
    sizes = {(frame["w"], frame["h"]) for frame in seq}
    if len(sizes) != 1:
        raise ValueError("Mixed frame sizes in " + name)
    w, h = sizes.pop()
    preview = px("preview", sprite, name, "--frames", still, "--clip", "idle")
    shutil.copyfile(work / preview["zoom"], OUT / (name + ".png"))
    shutil.copyfile(work / preview["gif"], OUT / (name + ".gif"))
    png = base64.b64encode((work / entry["png"]).read_bytes()).decode("ascii")
    return dict(id=label, title=doc["title"], focus=focus, width=w, height=h, fps=clip["fps"],
                frames=seq, png="data:image/png;base64," + png)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--before", type=Path, help="Previously generated pixel-review.html")
    args = parser.parse_args()
    if args.before:
        previous = args.before.read_text(encoding="utf-8").split("const samples = ", 1)[1]
        older, _ = json.JSONDecoder().raw_decode(previous)
    examples = [render(*case) for case in CASES]
    if args.before:
        for idx, new in enumerate(examples):
            old = older[idx]
            for key in ("id", "title", "width", "height", "fps"):
                if new[key] != old[key]:
                    raise ValueError(f"Incompatible {key} for {new['id']}")
            if len(new["frames"]) != len(old["frames"]) or not old["png"].startswith("data:image/png;base64,"):
                raise ValueError(f"Incompatible atlas for {new['id']}")
            new["before"] = {k: old[k] for k in ("png", "frames")}
    template = (HERE / "review.html").read_text(encoding="utf-8")
    data = json.dumps(examples, ensure_ascii=False).replace("<", r"\u003c")
    page = OUT / "pixel-review.html"
    template = template.replace("/*REVISION*/", hashlib.sha256(data.encode()).hexdigest()[:20])
    page.write_text(template.replace("/*DATA*/[]", data), encoding="utf-8")
    print(page)
