# このゲーム固有の設計原則

（ここに、このゲームだけの原則を書く。共通の作法はエンジン側の AGENTS.core.md が
sync で AGENTS.md に入るので、重複して書かない。書いたらこのゲームのフォルダで
`make sync-agents` を打って AGENTS.md に反映する。）

例:
- 画面に文字を出さない。すべて絵と音で伝える。
- プレイヤーは死なない。失敗は時間の損だけで表す。

## 状態の置き場

- 場面の値は場面の enum（`World.Screen` の case の payload）の中に・Doc と描く元は `Res` に。World の一番上の欄に足していかない。

## このゲームの画風

<!-- 直下の「最初に決めて…」の定型文は bin/fge status の未記入判定と結合している。Makefile の new-game が各テンプレへ注入する仮置き行も同じ定型句を使う。文言を直すなら 3 箇所とも直す（このコメント自身に全文を書かないのは、書き込み後も残って判定を誤らせるため） -->
（**最初に決めて、ここに 2〜3 行で書く。** 何を見て育った絵か・色は何色でいくか・
何をしないか。テンプレの見た目をそのまま引き継がない — 骨組みが持っている
「暗い空 + 光る地平 + 塵」は数ある画風の 1 つでしかない。）

例:
- 明るい紙に水彩。輪郭線は茶色の細線。加算のグローは使わない（白地では見えない）。
- 色は 4 色だけ（紙・空・主役・影）。階調はディザで作り、色を足さない。

## 見本の部分（外したらこの節を消す）

このテンプレートの主人公（歩く光）・`KeysDoc`（キー割り当ての Doc）・`SampleDoc`（値を Doc に出す見本）は見本。
自分のゲームに要らなければ、**この順**で外す（上から外せば、コンパイルエラーの直しは順に 0〜1 回で済む）。

1. **テスト**を外す: `test/TestStarts.flix` は丸ごと（主人公だけ）。`test/TestDocs.flix` の sample・keys の 5 本と `test/TestRules.flix` の主人公の 4 本。`TestRules.res()` は欄 2 つ（sample・keys）を渡すので、外した Doc の欄も消す。
2. **src の使う側**を外す: 主人公は `World`（`SessionRec`・`heroAt`・`heroBox`・`placeHero`・`moveHero`）・`View`（halo・hero）・`Starts`（at）・`E2e`（x・y の問い）・`e2e/walk.flow`・`assets/__NAME__.sprite.json` の hero・`Res.shadeRamp`。
   `KeysDoc` は `Res`（`Docs`・`Res`・`withKeys`）・`Controls`（`inputOf`・`loadDocs`・`reloadKeys`・`docTable`）。`SampleDoc` は `Res`・`Controls`（`loadDocs`・`reloadSample`・`docTable`）・`World.moveHero`（speed）・`DocSchemas`。
3. **Doc とファイル**を消す: `src/KeysDoc.flix`・`assets/player.keys.json`・`assets/keys.schema.json`、`src/SampleDoc.flix`・`assets/sample.kind.json`・`assets/sample.schema.json`（改名するなら `sample.*` も一緒に）。
4. `project.json` の `editor.resources`（keys・sample）を消す。
5. `src/DocSchemas.flix` から消した Doc の行を消し、`make doc-schema` で schema を書き直す。
6. `README.md`・この `AGENTS.local.md` の主人公の説明を書き直す。

- `SampleDoc` の `quitPrompt` は見本でない（終了の確認の文）。`SampleDoc` を外すなら `View.inputOf` の参照を先に直す。
- 消した Doc を引くテストが 1 つでも残ると `make test` がコンパイルエラーで止まる。1 の順を守る。
- 外し終えたら `make check` → `make test` → `make lint` を通す。
