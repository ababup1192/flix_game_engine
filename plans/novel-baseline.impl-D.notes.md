# impl-D（conversation の openAtWith）引き継ぎメモ
- 足した: `Conversation.openAtWith(storage, program, node, line, now, hooks, w)`。openAt はこれへ委ねる（YarnStorage.empty()）。openAt/openWith の並びに合わせ storage が先頭。
- plugin.json の usage と mod の頭の例に 2 手順（sayLineBefore → openAtWith → revealAll+advance／YarnPatch.applyTo した program を渡す）。
- テスト 6 件（行から始まる・$変数が入る・行の前のコマンドが出ない・存在しない行は空・コマンドの行の手順で Live で 1 回・次の台詞で止まる）。bench/dialogue_sample で 216 件緑。
- 変えた所: テストは YarnLines を呼ばず直前の台詞の行 3 を直書き（bench の engine 0.129.0 に YarnLines が無く緑にならないため）。
- bench/dialogue_sample の plugin check は backlog/save/save-slots の写しが元と違うと出る（この作業の前から。別担当の変更待ち）。conversation は一致。
