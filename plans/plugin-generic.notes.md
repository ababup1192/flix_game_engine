
## 担当 B（案内・save の例）
- 確かめ: Hash01（at・indexOf・pickBy・Key）・Grid（cellsOfRows・dimsOfRows）は api どおり。guide の置き場は tools.md（言語の小道具の行が並ぶ・keywords に 乱数/ランダム/seed/命中/Hash01/地図/マップ/1 字 1 マス/Grid/JSON を読む/JsonCodec を足した）。pluginhint は plugin の name+summary に語が当たる時だけ 1 行足す仕組みで、今回は触らない。
- 書いた: flix-docs SKILL.md:91・reference.md:91 の乱数の行・tools.md に 3 行（乱数・地図・JSON）・plugins/README.md に「決めなかった候補」menu・save の plugin.json usage と README の一覧に、test/TestPluginSave.flix の toJson・fromJson を指す 1 文（例は既にあったので新しい例は足さない）。
- 回した: plugin check OK・hooks/plugins の go test 緑・guide 乱数/地図/json は新しい行が出る。doclookup の TestRecallDev・TestRecallTune272 は guide の編集を外しても同じ数字で落ちる（私の変更前から。別件）。
