# doc-record-list 引き継ぎメモ

## 段 1（調べる）で読んだ物と分かったこと
- `DocField.record`（DocField.flix:78）は `Access.Nested({get,set,rows,known})`。読みは `Internal.recordOf`（中が 1 つでも不正なら Err で全体を seed のまま・1 行）。
  schema は `recordSectionOf`（kind=record・fields）。`Access` を網羅で match する所は `decodeAt`・`encodeAt` の 2 つ。`sectionAt`・`notesAt`・`DocSpec.hexAt` は `_` を持つ。
- `DocSpec` は rows を読むだけで Access の中身を見ない（readField → decodeAt → notesAt）。`toSchema` は `sectionAt` を呼ぶだけ。`schemaDiff` は pretty 文字列比べ。→ DocSpec 本体は直さなくてよい。
- **Studio の schema 方言にはすでに `kind:"list"` がある**（templates/*/assets/scenes.schema.json・hd2d decor.schema.json は手書き。Doc 側は `"props": [ {…}, … ]` = 節の鍵 → 行の配列）。
  engine 側の `Schema.SectionKind.RecordList`（Schema.flix:60）も同じ名前。中の欄は `type`・`label`・`order`・`default`・`min`・`max`・`required` を持つ（= `fieldsSchemaOf` が inRecord=true で出す形と同じ）。→ engine が schema を書けば Studio の表編集は既にある（Studio は別リポで、ここからは読めない。decor の min/max/default で裏づけ）。
- go: `docshape` は schema の `fields` の値にも label か description を要求する（nestKeys=["fields"]）。他の go（doclookup など）は DocField・schema の形を見ていない。go の直しは無し。
  forbid.json の `doc-by-hand-or-codec` の hint が「行の表など DocField に無い形の Doc だけ JsonCodec のまま」と言っている → recordList を足したら文を直す。
- layers.json の `frozen.unusedPub` に未使用 pub が並ぶ。足した pub は使う所（テスト）が要る。例外は作らない。
- ベンチの実物: e1 BalanceDoc 13,077B のうち `DocField.record` ブロック 12 個が 7,335B（敵 4×≈820・呪文 2×578・道具 3×≈480・武器 3×≈490）。f1 は 16,265B・平らな欄 59 本（e1〜e4・w1〜w3・i1〜i3 の番号付き）。d2 RpgDoc 10,147B・c2 13,670B は JsonCodec で手読み（levels・weapons・items・spells・monsters の 5 表 + text の Map）。
- refactor は --cached の show・outline・search だけ（java なし）。.flix に grep は使っていない（JSON・go・md・schema は grep/python）。
