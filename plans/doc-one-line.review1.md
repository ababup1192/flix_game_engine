# doc-one-line 計画のレビュー 1（設計のレビュー）

対象: `plans/doc-one-line.md`（案 A・B・C、推し B）。コードは直していない・java は回していない（refactor は `--cached` の search・show・outline だけ）。

## 点数: 72 / 100

今の形の調べ（7〜9 か所・型で分かれる理由・rpg と hd2d の材料）は正確で、案 B の型の骨組みも Flix で書ける見込みが高い。
減点は「engine に入れる理由（汎用性）の裏付けが薄いのに口が多い」「名前」「起動時の読み込みの意味が未定義」「直す所の漏れ」。

## 確かめたこと

### (a) 型が書けるか・既存の口と重ならないか

- `DocRow`・`schemaFiles` は engine に無い（search 0 件）。`loadAll` は `DocTable.reloadAll`・`UiSpec.reloadAll` と字が近いが衝突はしない。
- `Asset` は engine にすでに「テクスチャ・音・フォント」の意味で使われている（`LoadProgress.LoadWaitReason.Assets`・`LoadProgress.AssetDownloads`・`App.withMissingAssets`・`Render.assetNames`・`RenderPaint.loadAssets`・`UiSpec.spawnAsset`）。下の「必ず直す 2」。
- 層: `Resources` は app、`DocSpec`・`DocTable` は framework（`bin/lint-rules/layers.json` の rules[6]・[7]）。app → framework は deps にあるので Resources → DocSpec は例外なしで通る。新しいファイルを作らない方針も正しい。
- Flix の型:
  - `pub def docRows(): List[Resources.DocRow[Res, w]]`（w が戻り値だけに出る）は `def empty(): List[a]` と同じ形で書ける。`Resources.schemaFiles(Res.docRows())` で w が決まらないのも、型クラスの制約が無いので問題にならない。
  - 行は Doc の型 `d` を closure に閉じ込めるので、違う Doc を 1 つの List に並べられる（`DocSpec.file` が Object へ消している所を消さずに済む）。正しい。
  - `load`・`reload` の効果は record に入れる以上 `\ Fs.FileRead` に固定するしかない（`\ ef` で受けても List に並べた時点で 1 つに揃う）。`DocTable.Entry` も `\ {Fs.FileRead}` 固定。純粋な名前付き def（例: 効果なしの loader）を `\ Fs.FileRead` の引数へ渡せるかは Flix の subeffecting 次第で、lambda で包めば必ず通る。計画の「最初に確かめる」は妥当。実装の最初に 30 分の spike（engine_world/test に 1 本）で決め、通らなければ guide の書き方を「lambda で包む」に固定する。
  - `DocSpec.asset(spec(), defaultRec(), Doc.Doc, {…})` の enum の tag を関数として渡す形は書けるはず（spike で一緒に確かめる）。

### (b) アトラスを 3 回生成する問題

計画の見立てより軽い。`Res.defaults()` は `PxSpriteDoc.empty()` で生成、docRows の順（game・keys・theme・sprite・shader）では theme 行も sprites が空のうちに生成する。中身のある生成は sprite 行の 1 回だけで、今と同じ。
`PxSpriteAtlas.bake` は空の Doc で `bakeChecked` が最小の辺で通る形（失敗の 1 行は出ない見込み。TestRules が今も空で `Res.build` している）。
ただし**行の順に依る**（sprite を theme より前に置くと重い生成が 2 回）。docRows の注記に「アトラスを作り直す行は、生成する元が全部そろう最後の行が重い生成になる」と書き、起動時間の測り（検証 4）は 1 回で十分。F1 の一括は今も 2 回生成していて変わらない。

### (c) 読み込みが 1 か所になるか

起動（loadAll）と保存即反映・F1（docTableOf）が同じ `load` closure を通るので、loadDocs と docTable の二重書き（2D の loadShader）は本当に消える。
ただし `loadAll` が `entry`（Entry → Entry の関数）で被せた `ReloadOn` を見るかが未定義（必ず直す 3）。`FlowVideo` の `Controls.loadDocs()#game` が全 Doc を 2 回読むのは今と同じ（直さなくてよい）。

### (d) 移行と検証

- engine は口を足すだけなので、rpg・hd2d・retro3d・外のゲームは壊れない。正しい。
- しかし `agents-pack`（wire-doc・quality-assurance・AGENTS.core）は全ゲームへ配られる。新しい手順だけに書き換えると、古い game-starter から作った外のゲーム（Docs・build・docTable の形）で AI が `Res.docRows` を探して迷う。手順は「`Res.docRows` があれば 3 行・無ければ今の 7 か所」の 2 通りを並べるか、guide の行で分ける（気になる点 5）。
- 検証の段（engine の絞ったテスト → TestDocs・doc-schema の diff 空 → reference-check のバイト一致 → active-docs.json の前後比べ → agent-eval）は筋が良い。F1 の一括の後の Res が前後で同じことも足す。

### (e) B と C の比べ方

C の弱み（C1 は JSON に Flix の名前・C2 は `res#docs#theme` の 1 段・元が 2 つ・DocField の種類を Go に写す）と見積もりは公平。
不公平なのは B の「AI が覚える形も asset が 1 つ増えるだけ」。ゲームが触る口は `DocSpec.asset`・`Resources.assetRow`・`docRow`・`loadAll`・`docTableOf`・`schemaFiles` の 6 つと型 2 つ（さらに settleOn・mapEntry・unnamed）。数を正しく書く。
そして**比べる相手に「engine を直さずテンプレの中で同じ表を持つ案（B0）」が無い**（必ず直す 1）。

## 必ず直す点

1. 案 B0（engine 無変更。`Res.flix` か `src/doc/` に 30 行ほどの行の型と loadAll・docTable・schemaFiles を置き、中は既存の `Resources.reloadRow`・`DocSpec.file` を使う）を A・B・C と並べて比べる。engine 拡張にする根拠（汎用性）は「rpg・hd2d は loadAll を使わない」「settleOn・mapEntry・unnamed は 2D・3D に使う所が 0」で今は薄い。B を推すなら「外のゲームへ配るのに engine の口が要る理由」を 1 段落で書く。
2. `DocSpec.Asset` の名前を替える。engine の asset はテクスチャ・音・フォントの意味ですでに使われ、Bevy の Asset も「読み込んだ物の型」で「置き場 + 既定値 + spec の宣言」ではない。候補は `DocSpec.DocFile[d]`（`assetRow` は `docFileRow`）など、Doc のファイルの宣言と読める名前。
3. `loadAll` の意味を決めて書く: `ReloadOn.Watch`・`ReloadAll` の行（mapEntry で withoutReloadAll を被せた行）を起動時に読むか。`entry` が関数なので、loadAll は Entry を作らないとこれが見えない。game-starter だけなら「全行を並びの順に」で足りるが、DocRow の型に書いて決める。
4. 口を最小にする: 今入れるのは `DocFile`（旧 Asset）の作り口と読み口・`assetRow`・`docRow`・`loadAll`・`docTableOf`・`schemaFiles` だけ。`settleOn`・`mapEntry`・`unnamed`・`defaultsOf`・`docPathOf` は使う所が 2 つ出てから（hd2d の loadAllResult と同じ物差し）。engine の L4（参照 0 の pub）は publicApi に足さず、テストか呼び手で通す。
5. テンプレの lint（pub-no-caller）で外れる pub を計画に並べる: 2D の `GameDoc.spec`・`KeysDoc.spec`・`ThemeDoc.spec`（asset の中からだけ呼ばれる）・`Res.withTheme`・`withSprites`、3D の `withLook` と 4 つの `*Doc.spec`、`*.path()` の残りの呼び手。`bin/fge refactor make-private` で外す手順を段に入れる（allowIn を足さない）。
6. 文書の直す所の漏れを足す: `docs/startup.md` 24 行（`loadDocs(): Res.Docs`）・`docs/shader-doc.md` 16 行（`Controls.docTable` に reloadRow を足す）・`docs/flix-conventions.md` 82 行・`.claude/skills/quality-assurance/SKILL.md` と `agents-pack/skills/quality-assurance/SKILL.md` 40 行（`DocSchemas.files()` へ 1 行足す）・`.claude/skills/doc-design/SKILL.md` 81 行・`go/internal/recordwrap/world_test.go` 32 行の `Res.Docs`（fixture なら直さなくてよいが確かめる）。

## 気になる点（80 点以上でも直したい）

1. `docRow` の load は `String -> d \ Fs.FileRead` で受け、path は 1 回だけ渡す（`Resources.docRow("sprite", spritePath(), PxSpriteDoc.load, withSprites)`）。今の形だと監視する path と読む path を 2 回書き、食い違いうる。shader は `p -> ShaderJson.loadOr(ShaderDoc.demoSurface(), p)`。
2. `settleOn` の打ち間違いを `bug!` で止めるのは error-handling の「プログラマの前提が破れた所」に当たるが、使う所が 0 なので入れる時に決めればよい（入れるなら TestDocs で照らす方が軽い）。
3. `test/TestGame.flix` の「`Res.build(docs)` は docs のまま使う」は「`Res.build(docs)` を `docs` に、`Res.build(Controls.loadDocs())#atlas` を `Controls.loadDocs()#atlas` に」と書く。3D の `TestRules.res()` は `Res.defaults(Nil)`、`TestLevel` の `docs(): Res.Docs` は型を `Res.Res` へ。
4. 3D の `Res.defaults(hero)` で 2D と `defaults` の引数がずれる。テンプレどうしでそろえる必要は無いが、guide に書く手順は「defaults に欄を 1 つ」で同じなので問題は小さい。
5. 移行メモ・guide に「Res.docRows が無いゲーム（古い形）は今の手順のまま」を書き、agent-eval のお題は新しい形と古い形の両方で回す。
6. lint の rule-to-view の文言「Doc を読む所は App の境目に置く」と、読み込みの closure が Res（規則の側）へ移ることの関係を 1 行書く（呼んでいるのは Doc の mod なので規則には当たらないが、読む人が迷う）。

## 推しの案への賛否

表 1 枚から読み込み・読み直し・schema を作る考え方には賛成。ただし engine に入れるかは B0 と比べてから決める（今の材料なら、まずテンプレの中で入れて 2 つ目の使い手が出たら engine へ上げる方が決まりに合う）。

## 人へ聞くべき問い（絞り込み）

1. engine に口を足すか（B）、まずテンプレの中に置くか（B0）。計画の問い 1 をこの 2 択に絞る。
2. 名前: `DocSpec.Asset` を `DocFile` などへ替えてよいか（問い 2）。
3. 口を最小（settleOn・mapEntry・unnamed は後回し）で入れてよいか（問い 4 は「後回し」で閉じる）。
問い 3（アトラスの生成し直し）は上の (b) で答えが出たので人へ聞かなくてよい。問い 5（editor.resources の照らし）は Go の doc-shape と重なるかを担当が調べてから。
