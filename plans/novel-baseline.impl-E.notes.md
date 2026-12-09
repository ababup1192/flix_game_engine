# novel-baseline E: plugins/portraits — 引き継ぎメモ

ブランチ: worktree-agent-a297fd07a18a006c9。回した場所: bench/dialogue_sample の `bin/fge test`（159 件緑）。

## 作った物
- `plugins/portraits/`（plugin.json・src/Plugin.flix・src/Plugin/Portraits.flix・test/TestPluginPortraits.flix）。`requires=[]`。
- `bench/dialogue_sample` へ `plugin add portraits`（project.json の plugins・写した src と test）。

## 計画から変えた所
- `withSpeaker(now, config, speaker, st)`: config を足した。地の文（None）を Narration.Keep の時に前の話し手のままにする判断が口の中に要るため。
- `targetOf(cue, st)` を pub に足した。ゲームの `needs`（出す前に届いていてほしい絵）が Cue の出す形を引くのに使う。
- State は record の alias（previous・speakerSince を持つ）。話し手が替わった時の明るさのつなぎに前の話し手が要る。
- `view` は下に敷いた前の形も 1 つの Placed（leaving=偽・同じ order）で返す。消え終わった物・重ね終わった前の形は、apply を通らなくても時刻で除く。
- `hideCues` は知らない位置も Err にした（ゲームは位置を表で照らすだけだった）。
- `hideCuesOfArgs` は all・名前・at= だけを 1 つの関数で扱う（ゲームの hideAllCues・hideAtCues に相当）。
- `markFromJson` は旧形 "prop"（null も）を読み、形の違う欄・figure の欠けた欄は Err。

## 足りなかった事
- `configOr`・`markOr`（Log.fellBackThen が stderr へ 1 行）のテストは書かなかった: テストの流し方が stderr に出ると失敗にする。成功側は configWith が通り、Err 側は configOf・markFromJson で確かめた。
- ゲームだけの欄（attach・markers・hideWindow・propsOnPage・portraitSlots・slideDistance）は Config に無い。ゲームが同じ Json から読む。
- 背景に付く絵は view に出る（kind=Character）。focus を掛けない判断はゲーム。
- 親の指定の置き場（main の plans/）はサンドボックスが worktree 外への書き込みを止めたため、このファイルは worktree の plans/ に置いた。

## 手数
refactor 約 25 回（search・show・outline・usages）。.flix への grep は 0（hook に止められた sed -n が 2 回あり show に替えた）。
