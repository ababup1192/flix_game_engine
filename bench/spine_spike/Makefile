# spine_spike — Spine の書き出し（skeleton の JSON・atlas）を自前の読み手で読み、骨アニメを headless で描き出す試作。
#   make render … debug/spine_wave.gif と debug/frames/spine_wave/*.png
#   make atlas  … 見本の部品の絵 assets/doll.png と doll.atlas を作り直す（engine の根の bin/py3）
#   make check  … 型検査だけ

.PHONY: render atlas check

render:
	../../bin/flix run --entrypoint SpineRender.all

atlas:
	../../bin/py3 tools/make_atlas.py

check:
	../../bin/flix check
