# Doc M0 引き継ぎメモ

## 設計
- `DocSpec.toJson(spec, seed): Json` — seed を Doc の JSON にする（to* = 型を変える・toSchema の隣）。鍵 `version` は 1（既存の Doc・versionLines・schema と同じ最上位の整数）。欄の変換は既存の `DocField.Internal.encodeAt`（schema の default と同じ物）を使い、`encodeRows` を pub にした。
- `DocSpec.writeMissingDocs(entries): List[String]` — write* は writeSchemas と同じ口。Doc が読めない（無い）時だけ toJson を書く。あれば触らない。
- `FileCheckOf` に `seedDoc`（toJson の出力）を足した（file が作る）。写しを 2 か所に持たず seed の 1 か所から。
- 雛形 game-starter・game-starter-3d の `DocSchemas.write` は writeMissingDocs ::: writeSchemas を 1 回で流す（project.json の task `doc-schema` はそのまま）。

## 確かめた
- bin/fge check OK・make test-engine_world 2260 件 緑（TestDocSpecWrite 19 件）。
- 雛形の check は engine が v0.127.0（writeMissingDocs 無し）を引くので、リリースして bump するまで落ちる（雛形の変更を戻すと OK）。
