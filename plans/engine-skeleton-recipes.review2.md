## plans/engine-skeleton-recipes.md（第 1 版）のレビュー 2 回目

**点数: 78 / 100**（1 回目は 62 点）

1 回目の必須 8 つは、どれも形の上では直っています。§1.2 の 23 行の表と §5.6 の完了の条件は、かなり良くなりました。
残る穴は次の 4 つです。
- (1) bench へ移す時の「パスだけ」の一覧が、lint まわりの templates/ 決め打ちを落としている。
- (2) Addons の型が「部品は読むだけの Ctx を見て、自分の State を返す」だけなので、最初の 3 部品のうち 2 つ（door-warp・sunset-sky）が書けない。Flix の書き方にも決まりが 3 つある。
- (3) game3d_full について、§4.3 の「生成と字まで同じ」と §5.3 の「重さを足す」が両立しない。
- (4) 段 4 が段 0 の結果によらず進む、という §0 の書き方と、段 4 が段 3 の game3d_full に頼っている事が矛盾する。

Flix の形は、scratchpad の使い捨てのプロジェクトで `bin/flix check` を流して確かめました（java は 1 本ずつ・6 回）。

---

### 必須の直し

**1. 段 1 の「パスだけ」の一覧（§5.2）と §1.2 の表に、templates/ を決め打ちしている所の漏れ**

1 つ目は、bench へ移すと lint がそのまま壊れます。
- `mk/game.mk:66-68` は `$(ENGINE_ABS)/templates/%` の中にいる時だけ `LINT_RULES_LINK := lint-rules-link` を立てます。315-320 行では engine の bin/lint-rules/*.json へリンクを張っています。bench/ の 3 本ではリンクが張られないので、lint:template-rules を bench の 3 本へ広げても、その場の lint-flixlint が規則を読めません。mk/game.mk は全部のゲームに効く物なので、直すなら一覧に書いてください。

次は、壊れはしませんが黙って範囲が減る・死んだ行が残る物です。
- `bin/lint-rules/forbid.json:135-136,144,153,218,400,424,469`: skip とパスの頭が `templates/` と `templates/rpg-starter/src/Shots.flix` などで決め打ち。
- `anim.json:26` と `ui-overflow.json:4`: `gameRoots: ["templates"]`。
- `check-refs.json:70`: `templateGlobs: templates/*/Makefile`。
- `precommit.json:468`: 頭が `templates/`。
- `go/internal/precommit/refdrift.go:41`: `templates/*/reference/SHA256SUMS.txt` の glob。reference の検査が外れる。
- `go/internal/status/status.go:209`。
- `go/internal/pxlib/colordoc.go:31`: `gameRoots`。
- `Makefile:151` の `TEMPLATE_DIRS`: render-par だけでなく、`make test ALL=1`（168）・render-changed（288-291）・`TEMPLATE_RULES_DIRS`（909）・test-pkgs（1788）も作る元。
- stage-engine.json の `templates` の項を、テンプレートごとの項に分けるなら、check-refs の束の検査（`testdata/lint/check-refs/no-templates-at-all`・`bundle-template-*`）と stageengine のテストへの影響も確かめる。

§1.2 に 1 行（例「#24 lint と precommit の templates/ 決め打ち」）を足し、§5.2 の直す所にも並べてください。

**2. Addons の型で、最初の 3 部品のうち 2 つが書けない（§4.1）**
- **door-warp**: `step: (Addons.Ctx, S) -> S` で、Ctx は読むだけです。部品はプレイヤーを動かせないので、ワープは書けません。骨組みが決める命令の enum を返す形にしてください。例: `step: (Ctx, S) -> (S, List[Addons.Cmd])`、`Cmd = Warp(place) | Play(sound) …`。骨組みの World の step がその命令を受けて動かします。scratchpad の試しで、この形が組めることは確かめました。
- **sunset-sky**: 空は `Scene3d.withSkySun` で場面に付く物で、足す絵ではなく差し替えです。`draws`（足す）の口では書けません。`scene: (Ctx, S, Scene3d) -> Scene3d`・`post: PostStack -> PostStack` のような「変える口」を足してください。2 つの部品が同じ物（空）を替えないよう、`addon.json` に `"overrides": ["sky"]` を書かせ、`addon check` で重なりを止める決まりも要ります。
- **部品の資源の置き場が無い**: `Addons.load` が読んだ Doc や形を、どこに持つかが書かれていません。World の `addons` と同じく、Res に `addons: Addons.Res` の欄を 1 つ置く形を決めてください。
- **flow の語彙**: `App.withFlow(table: Flow.Table[w])` は World の型 w を持ちます。部品は World を見ないので、作れるのは `(w -> S) -> Flow.Table[w]` のような w を引数に取る形だけです。`Addons.flows` の型を決めてください。生成する `Addons.flix` が骨組みの `World.World` を名指すのは、同じパッケージなので書けます。
- 最初の 3 つは状態が軽いので、この 4 つが見えにくくなっています。段 0 の試作（water・sunset-sky）で、少なくとも sunset-sky の差し替えは通してください。

**3. Flix 0.80 で `src/Addons.flix` を書く時の 3 つの決まり（試して確かめた）**
- (a) **部品の mod は `pub mod` でないと、外から見えない**（`Undefined type 'Addon.Water.State'` になる）。
- (b) **mod の名前とファイルの場所が一致し、親の mod のファイルが要る**（`Orphaned module: 'Addon.Water' (missing parent 'Addon')`・`Mismatched module and file`）。そのため次の形にする必要があります。
  - `src/Addon.flix`（`pub mod Addon {}`）を骨組みに置く。
  - 部品が 1 ファイルなら `src/Addon/Water.flix`。
  - 部品が複数ファイル（`src/Addon/Water/Doc.flix` = `Addon.Water.Doc`）なら、親の `src/Addon/Water.flix` も要る。

  §4.1 の「`addons/<名前>/src/` を `src/Addon/<Name>/` へコピー」はこの決まりを書いていません。`addon add` が親の mod のファイルを作るのか、部品が持つのかを決めてください。テストも `test/Addon/...` か `TestAddonWater` のような名前で分けて、ぶつからないようにする。
- (c) **空の record の型 `{}` は書けない**（`type alias State = {}` は「expected a type but found an effect」になる。`{}` が効果の空集合に読まれる）。部品 0 個の時に生成する `State` は `Unit` にする、と書いてください。部品の数で `addons` の欄の形が Unit と record に替わりますが、骨組みは持ち回るだけなので組めます。
- §4.1 の「`Addon.` はゲームが使わない（lint で止める）」も、コピーした後はゲームの物（§4.2）という決めと食い違います。lint で止められるのは「project.json の `addons` に無い `Addon.<X>` を新しく作る」ことだけです。そう書き直してください。

**4. game3d_full の 2 つの役が両立しない（§4.3 と §5.3）**
- §4.3 の 2 では、game3d_full が「骨組み＋全部の部品を `addon add` した結果と字まで同じ」です。
- §5.3 #4 では、そこに teacher_woman の骨つき glb・背景で読む props の束・大きいテクスチャを足します。
- 足した時点で字の一致は崩れます。次のどちらかに決めてください。
  - (i) 一致を見るのは生成物（`src/Addons.flix`・`src/Addon/`）と骨組みから来たファイルだけにし、重さは bench だけの層（`assets/stress/`＋bench だけの部品 `stress-assets`）に置く。
  - (ii) 重さの的を別の bench（例 `bench/web3d_stress`）に分ける。
- 名前の `game3d_full` は engine のパッケージ `engine_full` と読み違えます。`bench/starter3d_addons` のように中身が分かる名前を勧めます。

**5. §0 の「段 4 は段 0 の結果によらず進める」が §5.3 と矛盾する**
- 段 4 では retro3d の web-load-check・TestShaderVariants・lint の役を `bench/game3d_full` と game-starter-3d に移しますが、どちらも段 2・3 で作る物です。
- 段 0 で B が負け、段 2・3 が人に戻ると、段 4 は役の移し先を失います。
- §0 と §7 を「段 4 は段 3 の後。段 3 が無い時は retro3d を他の 3 本と同じく bench へ移して残し、消すのは段 3 が入った後」に直してください。人の決め（retro3d は消す）には時期の条件が付くだけです。

**6. 段 1 から段 2 の間、guide/web.md を sound-novel の web/ へ向けない（§5.5）**
- 3D のゲームを作る担当に、12,618 行のノベルのテンプレートを開かせることになります。これは、この計画が止めたい読み回しの種です。
- game-starter に `web/WebMain.flix`（rpg のは 18 行）を段 1 で足し、そこを指してください。2D の骨組みとして残す game-starter が web/ を持たない穴も、これで同時に塞がります。

**7. 段 0 の公平さと決め方（§2）**
- **n=1 で決まりうる**: 1 回戦と 2 回戦で 3.2 倍揺れた数を、各お題 1 回の 0.7 倍の線で決めています。足して流すのは 0.6〜0.8 倍の時だけなので、運よく 0.5 倍が 1 回出れば B に決まります。勧め:
  - 決める時は、B と A を少なくとも各お題 2 回にする。
  - または、n=1 で決めてよいのは 0.5 倍以下の時だけにする。
- **@22 分の入力の数は、早く諦めた回ほど小さく出る**: 作りの点が満点の半分（4/8）未満の回は無効か負けに数える、と書いてください。「作りの点 1 点あたりの入力」も並べると、読み違いが減ります。
- **B の試作の出来が、B の勝ち負けを決めてしまう**: 流す前に、試作の合格の線を書いてください。新しいゲームで `addon add water` と `addon add sunset-sky` を通し、flow が緑、`make render` の絵を目で見た、など。
- **B と C の束は、出す時の形と違う**: B と C の束は sound-novel を抜きますが、段 1 の後に配る束は sound-novel を含みます。§2.1 に「段 1 の後の束（game-starter・sound-novel）＋腕の物」として揃える方が、3 回戦の予測に近くなります。
- **採点を伏せきれない**: 絵と動画は伏せられますが、Doc のずれ・flow・テストの数はコードを読んで付けるので、`src/Addon/` で腕が分かります。伏せられるのは作りの点と不具合だけ、と書いておけば足ります。

**8. 「見えない条件」の作り方（§2.3・決め 3）**
- 作業場の `.claude/settings.json` に deny を書く案は、締める方向とはいえ、人の手の設定を新しく作る事です。人の了承が要ります。§10 の決め 3 に「了承が出るまで担当は書かない」と明記してください。§2.3 自身が書くとおり、deny は Bash の cat・grep・`bin/fge refactor` を止めきれません。
- 勧めの順:
  1. **会話の記録を後で調べて無効にする案を、主の網にする**（設定を替えない）。調べ方を先に決める: tool_use の入力（Bash の command を含む）に禁じたパスの頭が出た回は無効。
  2. **見つけにくくする**（設定を替えない・安い）。腕の作業場を `~/Documents/flix_ge_workspace/` の外（例 `~/cmp/`）に置き、`ls ..` で night_school や vrc_home_* が見えないようにする。
  3. **版の名前を替えるより、腕ごとの置き場にする**。`0.116.0-cmpA` のような版は、ゲームの flix.toml の依存の版と fpkg の置き場の名前に乗るので、版の字として通るかが確かめられていません。Makefile は既に `FGE_HOME` と `ENGINE` を読みます（`templates/rpg-starter/Makefile:17`）。腕ごとに置き場を分け、ゲームの `local.mk` の `ENGINE=` で腕の束を指す方が、版を替えずに済みます。`bin/fge` の側も同じ順で決めるかは確かめてください。
  4. deny は、人の了承があった時だけ、捨てる作業場の project 設定にだけ書く。
  5. 「流す間だけ他のフォルダを移す」案は不可。今もほかのセッションが vrc_home_* で headless を走らせていました（`vrc_home_flixge_bloomdiag` の java を確かめた）。

---

### あれば良い直し

- §5.4 の「`--topics 3d` だけなら止める」は、`fge new` と `make new-game`（`go/cmd_newgame.go` の scaffold 側の口）の両方で同じに効かせる。agent-eval のお題 `topics-choose`（`agents-pack/agent-eval/engine.json:672`）の期待にも `--template` を足す。
- §5.6 の「wasm の関数名の集合で、減った名前を 1 つずつ人に見せる」は、retro3d から game3d_full へ移すと数百の名前が出るはずです。engine の mod ごとに束ね、ゲームの側（SubtitleWrap など）の名前は除く、と決めておく。
- `sunset-sky` は空と海（waves）を持ち、water と中身が重なります。空だけ（`sunset-sky`）と海の波（water の Doc の欄）に分けると、overrides の重なりが出にくくなります。
- 段 0 の C の `docs/techniques/` は、B の動く部品から切り出したコードであることを書く（同じ中身の証し）。
- 段 1 の後も、engine のリポの中では `--template retro3d-horror-starter` で作れてしまいます（フォルダが残るため）。外した名前の表を引く時は、配る束かどうかで決める。

---

### §10 の決めへの意見

1. **§2.5 の決め方**: おおむね賛成。必須 7 の 2 点（n=1 で決めてよいのは 0.5 倍以下の時だけ・作りの点 4/8 未満は無効）を足してください。
2. **bench のフォルダ名は今のまま**: 賛成。基準の鍵（`rpg-starter__battle/…`・`rpg-starter/battle.png`）と web-size.tsv の行（basename）がそのまま使えます。Makefile:17 の ENGINE の既定（`../../mk/game.mk` と `../../templates` があれば `../..`）も、bench から変わらず効きます。必須 1 の LINT_RULES_LINK だけは直す必要があります。
3. **見えない条件**: 別案です。主の網は会話の記録の調べ＋作業場を workspace の外へ＋腕ごとの ENGINE。deny は人の了承がある時だけの上乗せにする（必須 8）。
4. **`--topics 3d` だけなら止める**: 賛成。make new-game の口とお題 topics-choose も揃える。
5. **段 0 はデスクトップのセッション**: 賛成。1・2 回戦と同じ条件で比べられます。
6. **段 1 を今やる**: 賛成。ただし必須 1 の一覧を足し、game-starter の web/ も同じ段で足す（必須 6）。見積もりは 2〜3 時間 → 3〜4 時間。
7. **ファイル名は段 2 で替える**: 賛成。

---

### refactor で引いた回数と、.flix に grep を使った所とその理由

- refactor は今回 4 回: search ×3（SkySun・withSkySun・withFlow）、show ×1（App.withFlow）。1 回目と合わせて 11 回。
- .flix に grep を使った所:
  - (1) `grep -m2 "^mod\|^pub mod"` を engine_world の 4 ファイルに。名前ではなく、mod の宣言に付く `pub` という書き方そのものを見るため。outline は宣言の名前を出すが、mod の頭の字は出さない。
  - (2) `git grep "topics[ =]+3d"` をリポジトリ全体に。旗の文字列（Go・JSON・md）を探す物で、.flix は当たらなかった。
  - (3) `wc -l` で WebMain.flix の行数を数えた（grep ではない）。
- Flix の形の確かめは、scratchpad の使い捨てのプロジェクトで `bin/flix check` を 6 回、1 本ずつ流した。場所は `/private/tmp/claude-501/-Users-abab-Desktop-flix-game-engine/fdbbc1b6-b0e3-422c-a1d1-08cc0a4abdb1/scratchpad/addons_probe`（リポジトリの外）。

### 残したプロセス

0 です。終わった後の ps に見えた java（PID 32312・34297）は `~/Documents/flix_ge_workspace/vrc_home_flixge_bloomdiag` の headless で、私の物ではありません。同じ scratchpad の `gpu_runs.sh`（PID 31033）も私が作った物ではなく、呼び手の側の物と見ています。リポジトリのファイルは書き換えていません（`git status` の ` M mk/game.mk` は始める前からの物）。