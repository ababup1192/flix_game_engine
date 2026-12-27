### 道具（引いて使う）
summary: 道具（engine の版上げ・片付け・書き換え・配る・テープ・ダッシュボード）と言語の小道具
keywords: カタログ, GameCatalog, sheet, 並べた 1 枚, contact sheet, engine-upgrade, worktree, rename, tape, dashboard, refactor, Sort, TextSplit, Num.sqrt, renderFrames, RENDER_FRAMES, sips, 切り抜き, 1 コマの ms, 乱数, ランダム, seed, 命中, Hash01, 地図, マップ, 1 字 1 マス, Grid, JSON を読む, JsonCodec
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| engine を最新の版に上げる | `bin/fge engine-upgrade TO=<版>`（版は `bin/fge status`） |
| 増えたルール・素材に名前を付けて一覧（カタログ）にする・名前から今の値と直す所を引く・名前の書き忘れを止める | `bin/fge catalog find <語>`・`catalog build`（名前は `GameCatalog.Entry` の enum に持たせる。作り方は `docs/game-catalog.md`） |
| lint かコミットが「ゲームのカタログが足りません」「どの項目にも出てこない値」で止まる | 出た物を `src/dev/catalog/` の項目に足し、「スターターの見本」の説明を書き直す（`docs/game-catalog.md` の「新しいゲームでは必須」）→ `bin/fge catalog build` |
| 増えた HUD の部品を何と呼べば良いか分からない・部品 1 つずつに名前を付け、画面の絵のどこがその部品かを一覧で見る | 描画物を `NamedItems.named(名前, …)` で包み、`bin/fge catalog build`（`docs/game-catalog.md` の 2 章。描く順番と見た目は変わらない） |
| 武器・敵・道具の絵や、ルールの動く説明（GIF）を並べた一覧のページを作る | `GameCatalog.detail(絵, 説明)` と `GameCatalog.stepClip`・`flowClip`。絵はコードから描く（`docs/game-catalog.md` の「絵と動く説明」）。描き直しは `bin/fge catalog build <項目の ID の一部>` |
| status に「engine <版> が手元にありません」 | `fge engines install <版>` |
| 同じ版で engine の束を新しくする | `bin/fge engine-upgrade`（lib の fpkg や packages.lock を手で替えない） |
| 残ったプロセス（ヘッドレスの Chrome）を止める | `make strays` → `make strays KILL=1`（ps や pkill で名前から止めない） |
| たまった git worktree を片付ける | `make worktree-gc` → `APPLY=1`（枝は残す） |
| Makefile・shell から python3 を呼ぶ（`tool 'python3' not found`） | レシピは `$(PYTHON3)`・shell は `$(ENGINE)/bin/py3`（素の python3 は lint-forbid が止める） |
| 描き出しを続けて流す時の JVM の立ち上げを省く | `HEADLESS_RESIDENT=1`（入口は `<名前>Job(req): Int32` と `jobs()`）・`bin/fge resident status` / `verify`・GPU の入口は常駐を通らない |
| 何枚も描き出して見る | `make render SHOT="a b c"`（1 回の JVM に並べる）。2 場面以上は並べた 1 枚 `debug/sheet.png` も書く（左上の番号が並び順・最後の行に対応）。個々の絵を 1 枚ずつ Read せずこれを 1 回見る |
| 描き出しを何コマ進めた絵にするかを変えて撮り直す（群れが動くまで・切り替えの途中） | コマ数を Shots に直書きして sed で書き換えない。`oneJob` の `env`（`App.Headless.envOf(req)`）から `Int32.fromString(Map.getWithDefault("RENDER_FRAMES", "180", env))` を読み、Shots へは引数で渡す（Shots は Headless を引かない）→ `RENDER_FRAMES=600 make render SHOT=main` |
| 描き出した PNG の一部を拡大して見る（python3・PIL は使わない） | `sips -c <高さ> <幅> --cropOffset <y> <x> debug/main.png --out debug/crop.png` → 要れば `sips -z <高さ> <幅> debug/crop.png --out debug/crop2.png` で拡大 → 切り抜きを Read |
| 1 コマが何 ms かを測る（flow の wait を変えて全体の秒から割る・`make render` を 2 回流して比べるのは測れない） | `make render` は cache が写すだけの回があり時間にならない。実機の 1 コマは `App.withDiagnostics` → `FrameDiagnostics.summaryLines`・`FLIX_GE_NO_VSYNC=1` で 60 fps の上限を外す（`bin/fge guide perf2d`・engine の `docs/performance.md`） |
| F8 のチケット・閉じる | `debug/annotations/` の README → `world.json`・`bin/fge tickets close` |
| 直しが別の不具合を生んだ率 | `bin/fge tickets stats`（前の直しの候補は `suspects`） |
| fpkg で配るライブラリの pub を替える（「索引の外にもいる」） | 同じ操作に `--allow-external`（外の使い手は直らない） |
| 関数の宣言を探し、ファイルの中からその関数の本文だけを行番号つきで読む | 名前の一部で `bin/fge refactor search <語>` → `bin/fge refactor show <Mod.名前> --numbered` |
| record の欄の直の読み書きを口の関数へ替える | `bin/fge refactor field-to-accessor` |
| 欄の読みを別の引数の同じ欄へ（`w#x` → `res#x`） | `bin/fge refactor retarget-field` |
| 関数・型 alias・enum を別の mod へ移す | `bin/fge refactor move --def Mod.f --to Mod2` |
| 関数・型 alias・record の欄の名前を替える（sed で替えない） | `bin/fge refactor rename Mod.f --to g`・欄は `rename --label x --receiver T --to y` |
| 宣言の effect の列（`\ A + B`）を足す・外す | `bin/fge refactor change-signature --def Mod.f --add-effect E`・`--remove-effect E` |
| 手で直した後の確かめ | `bin/fge refactor verify`（`--with-tests` で verifyTests） |
| record の型に欄を足し、組み立てる所すべてに値を入れる | `bin/fge refactor add-field` |
| 同じ形の式をまとめて書き替える | `bin/fge refactor rewrite --from --to`・`--rule <規則>` |
| 式を関数に出す | `bin/fge refactor extract-function <範囲> --name Mod.f --all` |
| record の型に名前を付ける | `bin/fge refactor extract-type-alias --name Mod.T` |
| `case _` を書き出す・case の欄・引数を足す・消す | `bin/fge refactor --help` |
| ゲームを配る（Java の無い Mac・Windows・Linux・Steam Deck） | `make dist-macos` / `dist-windows` / `dist-linux` / `dist-all`（engine の `docs/dist.md`・Deck は `docs/steam-deck.md`） |
| 重い処理を順に流す | `bin/fge heavy <コマンド>`（`--help`・`--status`・`--history`） |
| 作業場を別の版のエンジンへ一時的に向ける | `bin/fge use-engine <版かパス>`・戻すは `--restore` |
| 人に案を見せて選んでもらう（ダッシュボード） | `bin/fge dashboard post <post.json>`（人は `make dashboard`） |
| 人の返事を拾う・済ませる | `bin/fge dashboard inbox`（`--json`・`--all`）→ `bin/fge dashboard resolve <id>@<at>` |
| 案を並べた静的な頁を作る | `reports/<名前>/proposal.json` → `bin/fge proposal build` |
| flow の動画にスマホで注釈を付けてもらう頁（テープ）。動画だけなら（頁が要らないなら）`bin/fge video <flow>`（始まりを `start` で組み、`in_`/`out_` で囲む） | `bin/fge tape e2e/tape.flow`（PC と並べるなら `TAPE_VIEWS="phone pc"`・engine の `docs/migrate-diff.md`「テープ」） |
| 選択肢の道ごとにテープを撮り分岐のグラフで移る | 結末ごとに同じ始まりの flow を書き `bin/fge tape e2e/a.flow e2e/b.flow`（`bin/fge tape --group debug/tape/a debug/tape/b`）・公開は `bin/fge tape publish debug/tape/a debug/tape/b` |
| テープを撮るのが遅い・分岐が多い | `bin/fge tape` は `bin/fge export-web --reuse` を使う（組み直させるなら `TAPE_WEB_REUSE=0`・ログは `$(TAPE_WEB)/export.log`）・並べる本数は `TAPE_JOBS`（既定 2） |
| テンプレートを当て直す前後で同じ動きか確かめる | sound-novel-starter の子で前の版 `make migrate-baseline`・新しい版 `make migrate-new`・手触りは `make migrate-video`（engine の `docs/migrate-diff.md`「ゲームの make の口」） |
| 移行の記録を撮るのが遅い | `make migrate-new` の動画は `MIGRATE_VIDEO=1` の時だけ・基準に上げる前は `bin/fge migrate fill` |
| 移行の比べで「基準と新しい撮りの描き手が違う」と止まった | 基準を `make migrate-baseline MIGRATE_OVERWRITE=1 MIGRATE_PAINT=gpu` で撮り直す（CPU なら `MIGRATE_PAINT=cpu`） |
| テープの頁を GitHub Pages に置き URL を渡す | `bin/fge tape publish debug/tape/<名前> --repo <owner/name>`（既定は dry run・push は `--yes`・`--wait`・初回は `--init`・Pages は枝の docs フォルダ） |
| テープの push が `remote unpack failed` で落ちる（100 MB） | `bin/fge tape publish --yes` が縮める・古いゲームはテープの写しを engine の `mk/tape.mk` の include に替える（`TAPE_X264`・`TAPE_AAC`） |
| テープの置き場の一覧（README・`games/<game>.md`）を作り直す | `bin/fge tape publish --reindex --repo <owner/name>`（過去の公開は `--seed-from debug/tape/published.jsonl`） |
| 列を並べ替える（同じ鍵は来た順） | `Sort.sortStableBy(鍵の関数, 列)`（標準の `List.sortBy` は二乗） |
| 戦闘の命中・落とす物など、遊びの結果に効く乱数（乱数・ランダム・seed。flow の再生とセーブで同じ目にする） | `Hash01.indexOf({ index = ターン数か敵の番号, channel = 何の目か }, n)`・`Hash01.pickBy(鍵, 列)`（`Math.Random` は結果に効かない飾りだけ・`bin/fge api Hash01`） |
| 文字の行で地図を書く（地図・マップ・1 字 1 マス） | `Grid.cellsOfRows(rows)`・`Grid.dimsOfRows(rows)`（短い行はそのまま受ける・`bin/fge api Grid`） |
| JSON を読む・組む（値 ⇔ JSON） | `JsonCodec.expectObject`・`encodeObject` など（`bin/fge api JsonCodec`・例は写した save の test の `toJson`・`fromJson`） |
| 字を区切る・行に分ける（ブラウザ版に正規表現を入れない） | `TextSplit.split(区切り, s)`・`TextSplit.lines(s)`（標準の `String.split`・`lines` は lint が止める） |
| 面の中で平方根・長さ 1 | ShaderDoc の `math1` の `sqrt`（`UnOp.Sqrt`）・`ShaderDoc.lengthOf` / `normalized`（近い値で代えない） |
| 系・View の中で平方根・sin・cos・atan2・π | `Num.sin`・`Num.cos`・`Num.asin`・`Num.log`・`Num.sqrt`・`Num.atan2`・`Num.pi`・`Num.tau`・`Float64.pow`・`Float64.exp`（`java.lang.Math` を呼ばない） |
| 系で IO を測る（bench） | `App.launchForBench`（`App.launch` は純粋な `App[w, {}]` だけ・`unchecked_cast(… as _ \ {})` と `unsafe` は lint-forbid が止める） |
| 使われない pub・use を消す | `bin/fge refactor usages --unused` → `remove-dead`・`make-private`・`remove-use` |

## AIメモ

- 区間メモの `range` は `startFrame` から `endFrame` まで（`fps` は60）。開始フレームだけで判断せず、範囲内の動きと前後のつながりを確認する。再生には同じ録画履歴が必要。
- 区間メモでは `recording.presses`（キー・ボタンの開始から終了直前まで）と `recording.pointer`（フレームごとのマウス移動量）を確認する。ゲームのフレームをサンプリングした概算で、`truncated` が true なら一部のみ。
- AIメモに `snapshot.dataUrl` があれば、先頭の `data:image/jpeg;base64,` を除いてデコードし、黄色い囲みのある画像で対象を確認する。座標は `view.designWidth` と `view.designHeight` 基準。画像データそのものをログに出さない。画像のない旧メモは本文と対象を確認する。
