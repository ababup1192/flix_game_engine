# spine_spike — Spine の書き出し（skeleton の JSON・atlas）を自前の読み手で読み、骨アニメを headless で描き出す試作。
#   make render … debug/spine_wave.gif と debug/frames/spine_wave/*.png
#   make heroine … 立ち絵の "idle"（debug/heroine_idle.gif）。部品は make heroine-parts（art_src/ の codex の絵から切り出す）
#   make atlas  … 見本の部品の絵 assets/doll.png と doll.atlas を作り直す（engine の根の bin/py3）
#   make mesh-room … 絵つきの多角形の使い道 6 つ（debug/mesh_room.gif）。絵は make mesh-room-art（art_src/mesh_room の codex の絵を縮める）
#   make check  … 型検査だけ

.PHONY: render heroine heroine-parts atlas check mesh-room mesh-room-art

# 大きさは src/MeshRoom.flix の textures と同じ
MESH_ROOM_ART := flag:768:512 lake:768:512 slime:512:512 ribbon:768:256 card:512:768 glass:512:512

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

mesh-room:
	../../bin/flix run --entrypoint MeshRoom.main

mesh-room-art:
	mkdir -p assets/mesh_room
	$(foreach s,$(MESH_ROOM_ART),ffmpeg -loglevel error -y -i art_src/mesh_room/$(word 1,$(subst :, ,$(s))).png -vf "scale=$(word 2,$(subst :, ,$(s))):$(word 3,$(subst :, ,$(s))):flags=lanczos,format=rgba" assets/mesh_room/$(word 1,$(subst :, ,$(s))).png;)

check:
	../../bin/flix check
