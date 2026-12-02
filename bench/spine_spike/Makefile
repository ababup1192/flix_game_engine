# spine_spike — Spine の書き出し（skeleton の JSON・atlas）を自前の読み手で読み、骨アニメを headless で描き出す試作。
#   make render … debug/spine_wave.gif と debug/frames/spine_wave/*.png
#   make heroine … 立ち絵の "idle"（debug/heroine_idle.gif）。部品は make heroine-parts（art_src/ の codex の絵から切り出す）
#   make atlas  … 見本の部品の絵 assets/doll.png と doll.atlas を作り直す（engine の根の bin/py3）
#   make check  … 型検査だけ

.PHONY: render heroine heroine-parts atlas check

render:
	../../bin/flix run --entrypoint SpineRender.all

heroine:
	../../bin/flix run --entrypoint SpineRender.heroine
	../../bin/flix run --entrypoint SpineRender.heroineWave
	../../bin/flix run --entrypoint SpineRender.heroineMesh

heroine-parts:
	../../bin/py3 tools/make_heroine.py

atlas:
	../../bin/py3 tools/make_atlas.py

check:
	../../bin/flix check
