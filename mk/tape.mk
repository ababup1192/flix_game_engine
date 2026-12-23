# tape.mk — flow を動画にしてテープの頁を作る口（make tape・make tape-publish）。FlowVideo を持つゲームの Makefile が game.mk の後に include する。
#
#   include $(subst $(space),\$(space),$(ENGINE))/mk/game.mk
#   include $(subst $(space),\$(space),$(ENGINE))/mk/tape.mk
#
# WhyNot: game.mk に入れない — FlowVideo（src/render/FlowVideo.flix）を足したゲームだけが持つ口で、
# 持たないゲームの make help に使えない口が並ぶ。写して配らないのは game.mk と同じ理由（engine を直しても既に産まれたゲームへ届かない）。
#
# ゲームごとに変えてよい物（include の前でも後でも ?= を上書きできる）:
#   TAPE_X264 / TAPE_AAC   テープの mp4 の映像と音の旗（flow-mp4 の 3 つ目と 4 つ目）
#   TAPE_AFTER_EXPORT      ブラウザ版を書き出した後に流すシェルの 1 文（書き出し先は $(TAPE_WEB)/out。例: 元の wav を外す）
#   TAPE_VIEWS・TAPE_PLAY・TAPE_JOBS・TAPE_KEEP_FRAMES・TAPE_WEB・TAPE_WEB_REUSE は下の説明

# FlowVideo が書いたコマと音（$(1) のフォルダ）を H.264 + AAC の mp4（$(2)）に束ねるシェルの 1 文。映像の旗は $(3)、音の旗は $(4)。
# GPU で塗れた時は frames.mkv（幅と高さは engine が偶数にそろえる）、塗れない時は連番 PNG（縦の design は 540×1169 のように奇数のまま）。
# WhyNot: ffmpeg の探しを flow-mp4 の中に置く — sound-novel-starter の Makefile は FFMPEG を export せずにこの文を呼ぶので、$$FFMPEG の直書きでは PATH に無い機械で壊れる。
# WhyNot: crop を外さない — SoftRaster で塗った連番 PNG は奇数のままで、yuv420p の H.264 は幅と高さが偶数でないと ffmpeg が書かずに止まる。
flow-mp4 = fps=$$(cat $(1)/fps.txt); \
	if [ -f $(1)/frames.mkv ]; then frames="-i $(1)/frames.mkv"; else frames="-framerate $$fps -i $(1)/f%04d.png"; fi; \
	ff=$${FFMPEG:-}; [ -n "$$ff" ] || ff=$$("$(ENGINE)/bin/fge" ffmpeg --require) || exit 2; \
	"$$ff" -y -loglevel error $$frames -f f64be -ar 44100 -ac 2 -i $(1)/audio.f64 \
	  -vf "crop=trunc(iw/2)*2:trunc(ih/2)*2" $(3) -r $$fps $(4) -shortest -movflags +faststart $(2)
# テープ（make tape）の符号化: 字の頁が続くノベル向けに小さく（雨の降る 540×1170 の画面で 10 分 40 MB ほど・字は crf 20 と見分けがつかない）。
# 置き場（GitHub）は 1 ファイル 100 MB まで。bin/fge tape publish は 95 MB を超えた動画を同じ設定で縮めてから置く（go/internal/tape の ShrinkVideoArgs とそろえる）。
# WhyNot: crf 20 に戻さない — 雨や粒が動く画面は 1 分 75 MB になり、4 分で GitHub に置けなくなる。
# WhyNot: -preset veryfast にしない — 同じ大きさなら背景の雨がつぶれて汚い（字はどれも読める）。
TAPE_X264 ?= -c:v libx264 -preset slow -crf 32 -tune animation -pix_fmt yuv420p
TAPE_AAC ?= -c:a aac -b:a 96k
TAPE_AFTER_EXPORT ?=
HELP_SRC += "$(ENGINE)/mk/tape.mk"

# テープの頁（make tape FLOW=e2e/tape.flow → debug/tape/tape/index.html）。
# ① FlowVideo が flow を流してコマ・音（debug/video/<名前>）と tape.json を書き、② ffmpeg で video.mp4 に束ね、
# ③ bin/fge tape が strip.jpg と index.html を作る。debug/tape/<名前> には頁に要る物（tape.json・video.mp4・strip.jpg・index.html と、縦の分の tape-phone.json・video-phone.mp4・strip-phone.jpg）だけを置く。
# tape.json が書けない（同じ名前の mark・2 つ以上の .yarn にまたがる flow）時は FlowVideo が理由を出し、ここで止める。
# flow が途中で止まった時も、そこまでの頁を作ってから止まった印（終了コード 1）を返す。
# 分岐: 結末ごとに 1 本ずつ flow を書き（同じ始まりから別の選択肢を選ぶ）、make tape FLOWS="e2e/a.flow e2e/b.flow" で
# まとめて撮る。bin/fge tape --group が、選んだ道が分かれた所を分岐にして、頁のグラフの箱から隣の頁へつなぐ。
# 画面: 既定は縦（スマホを縦に持った時・FLOW_VIEW=phone）の 1 回だけ撮り、tape.json・video.mp4 に置く（頁は切り替えのボタンを出さない）。
# 2 つ並べて比べたい時だけ TAPE_VIEWS="phone pc"（縦の分は debug/video/<名前>-phone で撮り tape-phone.json・video-phone.mp4 に、PC の分は tape.json・video.mp4 に置き、頁は縦で開いて上のボタンで替える）。
# はじめから遊ぶ: 既定でゲームのブラウザ版も書き出し（bin/fge export-web）、各テープの play/ に写す。頁の上の「はじめから遊ぶ」がタイトルから開く。
# 後始末: mp4 に束ねたら元のコマ（debug/video/<名前>[-phone]・1 本で 8 GB を超えることがある）を消す。残すなら TAPE_KEEP_FRAMES=1
# （flow が途中で止まった時も残す）。同じ名前を撮り直す時は、前の debug/video・debug/tape の出力を先に消して置き換える。
# 書き出さないなら TAPE_PLAY=0（頁はボタンを出さない）。書き出しの作業フォルダと出口は TAPE_WEB（既定 /tmp/fge-tape-web/<ゲームのフォルダ名>）。
# 撮り直さない: 撮り終えた flow は debug/tape/<名前>/.shot に入力の指紋（git の HEAD・作業ツリーの差の中身・録画の jar・撮り方の版・TAPE_VIEWS と符号化の旗）と flow の道を書き、
# 次の make tape で指紋が同じなら録画を飛ばして頁だけ作り直す（書き出しが止まった後の打ち直しが数十秒で済む）。撮り直すなら TAPE_FRESH=1。
# 録画が git の拾うファイル（saves/ など）を木の中に書くゲームは、毎回指紋が変わって撮り直す（.gitignore に入れれば使い回せる）。
# 頁だけ: make tape-publish FLOW=…（か FLOWS=…）は録画に触らず、書き出し → TAPE_AFTER_EXPORT → 頁を作る。
# WhyNot: TAPE_NAME を消さない — ゲームの Makefile が自前の動画のターゲットから読む。
TAPE_NAME = $(basename $(notdir $(FLOW)))
# 中身は bin/fge tape（go/internal/taperun）。ここは make の変数を環境変数で渡すだけで、既定は fge が持つ:
#   TAPE_VIEWS="phone"・TAPE_PLAY=1・TAPE_JOBS=2・TAPE_KEEP_FRAMES=0・TAPE_FRESH=0・TAPE_WEB_REUSE=1
TAPE_WEB ?= /tmp/fge-tape-web/$(notdir $(CURDIR))
export TAPE_VIEWS TAPE_PLAY TAPE_JOBS TAPE_KEEP_FRAMES TAPE_FRESH TAPE_WEB_REUSE TAPE_WEB TAPE_X264 TAPE_AAC TAPE_AFTER_EXPORT
.PHONY: tape tape-publish video

tape: ## FLOW=e2e/<名前>.flow（か FLOWS="…"） [TAPE_FRESH=1] | flow を動画にしてテープの頁を作る（撮り終えた flow は入力が同じなら撮り直さない。頁が要らず mp4 だけなら make video）
	@$(FGE_RUN) tape "FLOW=$(FLOW)" "FLOWS=$(FLOWS)"

tape-publish: ## FLOW=…（か FLOWS="…"） | 録画に触らず、ブラウザ版の書き出しとテープの頁だけを作り直す（make tape が書き出しで止まった後）
	@$(FGE_RUN) tape-publish "FLOW=$(FLOW)" "FLOWS=$(FLOWS)"

# WhyNot: ここで ffmpeg・engine の確かめをしない — bin/fge video が java の前にする（make と素のターミナルで同じ止まり方にする）。
video: ## FLOW=e2e/<名前>.flow [FPS=30] [OUT=…] [CPU=1] | flow の mark in_/out_ の区間を音付き mp4（debug/video/<名前>.mp4）にする（頁・commit・ブラウザ版の書き出しは要らない）
	@test -n "$(FLOW)" || { echo "make video FLOW=e2e/<名前>.flow [FPS=30] [OUT=…] [CPU=1]"; exit 2; }
	@"$(ENGINE)/bin/fge" video "$(FLOW)" $(if $(FPS),--fps $(FPS)) $(if $(OUT),--out "$(OUT)") $(if $(CPU),--cpu)
