---
name: wire-doc
description: "まだコードに繋がっていない Doc(JSON) を loader（defaults・fail-open）と Res の欄・Resources.reloadRow で配線し、橋渡しテストを最大 3 本書く。JSON を作ったがまだコードから読んでいないとき、「この Doc を繋いで」と言われたときに使う。"
---

# wire-doc — 未配線 Doc の配線

引数: 未配線の Doc ファイル（例: `assets/foo.kind.json`）。

## 手順

0. **新しい Doc は `DocSpec` で書く**: `DocSpec.make("名前", List#{ DocField.float("鍵", r -> r#鍵, (v, r) -> { 鍵 = v | r }) |> DocField.range(..) |> DocField.label(".."), .. })`
   を 1 欄 1 行。読む・schema・既定値・範囲が 1 か所になり、`<種類>.schema.json` は手で書かず
   `bin/fge task doc-schema`（`DocSchemas.write`）が書き、テストは `Res.docRows` の行から照らしが作られる（古い形のゲームは `DocSchemas.files()` に 1 行足す。下の 4 は書かない）。
   手本は `DocSchemas.flix`・`ThemeDoc.flix`（入れ子は `DocField.record`）。キーの列や行の表など `DocField` に無い形の Doc だけ、次の手書きの loader。
1. 既存の Doc loader を1つ読んで、パターンを確認する
   （`fromJson` 系の変換、`defaults`（既定値はコード側）、fail-open —
   壊れた入力で落とさず既定値へ落とす）。
2. 同じ形で新しい loader を書く。`<種類>.schema.json` が無ければ書き、
   `project.json` の `editor.resources[]` に宣言する。
   Doc 本体には必ず `version` を入れる（無いと `bin/fge doc-shape` が止める）。
   schema は **sections 方言**で書く（engine リポの `docs/doc-conventions.md`
   「スキーマの書き方」）。
3. **`Res.docRows` があるゲーム（game-starter 2D・3D）**: Doc の mod に `file()`（`DocRow.docFile(spec(), defaultRec(), 包む関数, { doc = .., schema = .. })`。包む関数は Doc の enum の case）を置き、
   `Res`（`<ゲーム>/src/Res.flix`）に 3 行足す（欄・`defaults` の値・`docRows` の `DocRow.docFileRow(id, XDoc.file(), (d, r) -> { x = d | r })`）。
   読み込み・保存即反映・F1・Studio の「表示中」・schema の照らしは、どれも `docRows` から作られる。手書きの loader は `DocRow.docRow(id, path, load, set)`。
   後処理が要る Doc は包む関数の中に入れる。アトラスを作り直す行は、作り直す元がそろう行を最後に置く。
   **`Res.docRows` が無い古い形のゲーム**: Res の欄と `with*` を足し、保存即反映は `Controls.docTable` に
   `Resources.reloadRow(id, path, reload, settle)` の行を 1 つ足す（World に収め直す物が無ければ settle は `(_, w) -> w`）。
   Doc を World の欄に置かない（`bin/fge record-wrap` の world-resource が止める）。既存の行をお手本にする。
4. 橋渡しテストを **最大3本** 書く:
   - 壊れた JSON → 既定値へ落ちる
   - 1 フィールド上書き → その値だけ変わる
   - rows があるなら、rows の長さに追随する
   テストは出荷した JSON を読まず、Doc を `X.Doc.Doc({ 欄 = … | X.rec(X.defaults()) })` で自分で組む。defaults を使う期待値は欄を読む式で書く（quality-assurance）。
5. `bin/fge check` → `bin/fge test`（macOS と Linux では make check → make test でもよい）で確認して報告する。
