# engine を直す段取り（worktree・担当・設計の文書・スキル）

入口は [docs/engine-dev.md](engine-dev.md)。

## worktree と担当（サブエージェント）

**worktree を立てたら最初に `make worktree-seed WT=<worktree>`**（worktree の中からなら WT は省ける）。
git の外の依存（各パッケージの lib・`bin/flix.jar`・`bin/fge-go`・`build/gl-jar`・fpkg）を main から張る。
張らずに flix を流すと依存を Maven Central へ取りに行き、HTTP 429 で止まる。Studio の worktree も同じ `make worktree-seed WT=<Studio の worktree>` で張れる（Studio の main から張る）。
Maven の取り物（各パッケージの `lib/cache`）は共有の置き場 1 か所（`make mvn-cache-share`・`MVN_CACHE` で差し替え）を使う
（複数のプロセスが同時に使っても壊れない根拠は `bin/mvn-cache-share.sh`）。`bin/flix`・`bin/fge`（refactor・export-web・font-bake）・
ゲームの make は、flix を起こす前に lib/cache をその置き場への symlink にする。**`java -jar bin/flix.jar` を直に叩くとこれを通らず、
Maven へ取りに行く**ので、flix は `bin/flix`・`bin/fge`・make から流す。向いていない lib/cache は `make status` が 1 行で知らせる。

絵に触る担当には**「画素の差が出たら入れる前に止めて報告」**を依頼文に書く。前のコミットの後に `make render-all` で描き出した比べる絵（`build/shots/`）が
リファレンスと違うままのコミットは pre-commit が止める（意図した差は `make reference-update` の SHA256SUMS.txt を同じコミットに入れて通す）。
片付け: 担当が終わったら `make strays`（取り残された Chrome・http.server・ウィンドウ・窓なしのゲームの常駐）、worktree がたまったら `make worktree-gc`（どちらも一覧が先・止める / 消すのは `KILL=1` / `APPLY=1`）。

## refactor を engine の根で引く時

- **engine の根で引く時**: engine を直して `make sync-engine-full` した後もそのまま引いてよい（check・索引・lint は毎回 1 回きりの JVM で、今の lib の束を読む）。usages は bench の索引も引くが、欄・名前の字を含まない bench は問わない（型つきの索引を作りに行かない）。

## 設計の文書

- **絵の下限（矩形だけの画面から脱する 5 性質）**: [docs/drawing-floor.md](drawing-floor.md)
- **Flix の決まり（予約語・コメントの流儀）**: [docs/flix-conventions.md](flix-conventions.md)
- **層を置く物差し（抽象の境目は実装が 2 つある所にだけ・新しい機種の切れ目は、描画は `RenderList` の backend・入力と音とファイルは `Platform.Services` と Fs と LoadProgress の handler）**: [docs/flix-conventions.md](flix-conventions.md) の「層を置く物差し」
- **エラー処理（既定値で続ける / `Err` を返す / `bug!` で止める の使い分け）**: [docs/error-handling.md](error-handling.md)
- **z-index の範囲の地図（world / UI / Transition / HUD / デバッグの重なり順の仕切り）**: [docs/z-bands.md](z-bands.md)
- **性能（3 つの門・どこまで直すか・残っている二乗の一覧）**: [docs/performance.md](performance.md)
- engine_world の「やりたいこと → モジュール」逆引き: `make module Q=<語>` で 1 行ずつ引く（分野の目次は [docs/module-index.md](module-index.md)・本文は `docs/modules/<分野>.md`）
- **API の型・引数はソースを grep する前に** [docs/api-digest.md](api-digest.md)（全 pub 宣言の生成物）を引く
- 時刻だけで決まる動画（PV）・Blender や Python を呼ぶ手順の書き方: [docs/timeline-video.md](timeline-video.md)
- headless の描き出しを新しい場所で組むときの写経元: [docs/headless-render-recipe.md](headless-render-recipe.md)
- 音の付け方（効果音づくり・鳴らす配線・音の下限チェックリスト・外から持ってくる BGM と効果音のフリー素材の候補（ノベル・RPG・ファミコン風）と規約）: [docs/audio.md](audio.md)
- 時計（遊び・物語・実時間を型で分ける・ポーズ・ヒットストップ・止まる誤りと止まらない誤り）: [docs/clock.md](clock.md)
- セーブの後方互換（id で持つ・欄は既定値で読む・版と書き換え・見本のテスト・控え・未来の版・フラグ 1 つで潰さない）: [docs/save-compat.md](save-compat.md)
- 昔の設計書（今の実装の説明ではない・経緯を調べる時だけ）: [docs/archive/design-retained-static-geometry.md](archive/design-retained-static-geometry.md)（静的ジオメトリの retained 化）

## スキル


| いつ | 必ず引く |
|---|---|
| 新しいゲームを作り始めるとき・画風がまだ決まっていないとき | `/style-interview` |
| View / 背景 / エフェクトの画面を書く**前**（ドット絵の sprite.json は下の `/pixel-art`） | `docs/art-ref/visual-dict.md` |
| ドット絵（sprite.json）のキャラ・歩き・背景・小物を描く・直す・自己批評するとき（表でお題の種類のファイルだけ読む） | `/pixel-art` |
| pixel-art で足りない時だけ（色の予算・タイル地形は `retro-pixel.md`・48px 以上の顔や四足は `px-character.md`。節だけ引く） | `docs/art-ref/` |
| Flix を書く前・テストを書く前 | `/flix-docs` |
| コンパイルエラーが出たら | `/compile-fix` |
| テストを設計するとき | `/quality-assurance` |
| Doc(JSON) を新設・拡張するとき | `/doc-design` |
| 絵・演出を直すとき | `/render-loop` |
| templates/ を足す・直すとき | `/add-template` |
| バージョンを上げる・公開するとき | `/release` |
