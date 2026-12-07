## plans/engine-skeleton-recipes.md（第 2 版）のレビュー 3 回目（最後）

**点数: 86 / 100**（62 → 78 → 86）

2 回目の必須 8 つは、全部が中身まで直っています。特に良くなった所:
- §1.2 #24 と §5.2 の templates/ 決め打ちの一覧（LINT_RULES_LINK・REGRESS_DIRS・各 lint の json・refdrift。lint の当たりの数を前後で比べる条件つき）
- 段 4 を段 3 の後に置き、段 3 が無ければ bench へ移す形
- §2.5 の決め方
- game-starter の web/

80 点の線は越えていると見ます。残る必須は §4.1 の型の表を、engine の本物の型と Flix の決まりに合わせる事と、§2.3 の見えない条件の穴 1 つです。どれも計画の文を数行直せば済み、段 0 と段 1 を止める物ではありません（§4.1 は段 3 の前、§2.3 は段 0 の用意の中で直せば足ります）。

Flix の形は前と同じ scratchpad の addons_probe で、`bin/flix check` を 1 本ずつ 2 回流して確かめました。

---

### 必須の直し

**1. §4.1 の型の表を、engine の本物の型に合わせる**
- (a) **資源の `load(): Res \ IO` ではブラウザ版で動かない**。骨組みの Doc の読み込みは `Controls.loadDocs(): Res.Docs \ Fs.FileRead + IO + LoadProgress` です（retro3d の `src/Controls.flix:100`）。ブラウザ版は `web/WebMain.flix` が `WebFs.runFileRead` で `Fs.FileRead` を受けます。部品の `load` も同じ効果の列（`\ Fs.FileRead + IO + LoadProgress`）にし、骨組みの loadDocs の中から呼ぶと書いてください。glb のような重い物は BackgroundLoad の道を通るので、段 3 の部品は小さな JSON と起動の素材だけを読む、と線を引いておくと安全です。
- (b) **`scene(..., sc: Scene3d): Scene3d` の `Scene3d` という型は無い**。空は `Scene3d.withSkySun(sun: SkySun, s: Sky3d): Sky3d`（`engine/src/scene3d/Scene3d.flix:1010-1012`）で `Sky3d` を変えます。霧は `Environment3d` の `fog`（同じファイルの 187・192 行）です。「変える口」は替える物ごとに本物の型で書いてください。例: `sky: (Ctx, Res, S, Scene3d.Sky3d) -> Scene3d.Sky3d`・`environment: (…, Scene3d.Environment3d) -> Scene3d.Environment3d`。overrides の名前（`sky`・`fog`）も、この口に合わせて決めます。足す絵の `draws` が何の一覧を返すかも、型で書いてください。
- (c) **使わない引数は Flix 0.80 では誤り（試して確かめた）**。部品 0 個の時に生成する `step(ctx, res, s) = (s, Nil)` と `probes(get) = Nil` は、`Unused formal parameter 'ctx'`・`'res'`・`'get'` で落ちます。`_ctx`・`_res`・`_get` にすると通りました。§4.1 の「3 つの決まり」に 4 つ目として足してください。生成器は、どの部品も使わない引数に `_` を付ける。部品の作者にも、使わない引数に `_` を付けさせる。
- (d) **口の引数がそろっていない**: `post(ctx, s, p)` だけ `res` がありません。bloom の強さを部品の Doc から読むなど、Res は要るはずです。全部の口を `(ctx, res, s, x)` の順にそろえてください。
- (e) **Doc の保存で即反映する口が無い**: 骨組みの Doc は `Controls.docTable(): List[DocTable.Entry[Resources.With[Res, World]]]`（`Resources.reloadRow`）で、保存しての即反映と F1 の読み直しを受けています。表の `docFiles` は schema の検査だけなので、部品の Doc は保存しても効きません。`reloadRows` の口を足してください。生成した Addons.flix が、Res の `addons` の欄の中を差し替える取り出しと書き込みの組を渡す形にします。
- (f) **`Addons.Cmd.Play(sound)` が engine の音の仕組みと合わない**: `App.withAudio` は前後の World（`{ before, after }`）から音の名前を出す形です（同じコマに同じ名前が 2 回出ても 1 回だけ鳴る）。step が返す Play は、骨組みが「このコマの音」を World に持たない限り渡す先がありません。勧め: Play を外し、`audio(before: S, after: S): List[String]`（と、続く音の `sustained`）の口にして、withAudio と同じ考え方にそろえる。Play を残すなら、骨組みの World にこのコマの音の欄を置き、withAudio がそれを読む、と書いてください。

**2. §2.3 の見えない条件: パスの字を調べる網では拾えない道がある**
- `~/.flix_ge/workspace.json` が、作ったゲームの登録簿です（今は `/Users/abab/Documents/flix_ge_workspace/vrc_home_flixge` が載っている）。`~/.flix_ge/latest.json` もあります。
  - 腕の担当が `bin/fge new` やダッシュボード、status を使うと、道具がこの登録簿を読み書きします。会話の記録の tool_use の字には禁じたパスが出ないまま、他のゲームの場所が出力に出たり、腕のゲームが人の本物の登録簿に足されたりします。
  - workspace の AGENTS.md（`agents-pack/workspace/AGENTS.md:33`）は `~/.flix_ge/engines/` を名指しします。jdk も `~/.flix_ge/jdk` にあります。禁じたパスの頭に `~/.flix_ge/engines/` を入れると、文書どおりに動いた担当まで無効になりえます。
- 勧め:
  - **腕ごとに `FGE_HOME=~/cmp/fgehome_<腕>`** を作る（engines/ に腕の束、jdk はリンク、workspace.json は空）。こうすれば登録簿・latest・engines の全部が腕の中で閉じます。
  - 禁じる頭は「本物の `~/.flix_ge/engines/` と `~/.flix_ge/workspace.json`・他の腕の置き場」にする。
  - 試し流しの合格の線に「人の `~/.flix_ge/workspace.json` が流す前と同じ」と「jdk と Maven を取りに行っていない」を足す。
  - FGE_HOME をデスクトップのセッションへどう渡すかは、作業場の設定（env）を書く事になれば、deny と同じく人の了承が要ります。brief で毎回 export させる形は抜けやすいので、決め 3 で一緒に聞いてください。

---

### あれば良い直し

- §2.5 の無効の回の決まりで、A が同じお題で 2 回続けて 4/8 未満になった時に B をどう決めるかが書かれていません。案: B が有効なら、そのお題は B の勝ち。
- `bench/web3d_stress` は「骨組みのコピーから始めて重さを足す」ので、後で骨組みとずれていきます。字の一致を見ない的だと書き、骨組みの口が替わった時の追随は addon-check ではなく、web-load-check が赤で知らせる、と一行書いてください。
- flow の `probes(get: w -> State)` の w は、骨組みの `Flow.Table[Resources.With[Res, World]]`（retro3d の `E2e.table`）なので、World.World ではなく `Resources.With` です。生成が渡す取り出しは `ws -> ws#world#addons#water` の形になります。§4.1 の「World.World からの取り出し」は言葉だけの違いですが、Res も読める `get: w -> (Res, State)` にするかも決めておくと、部品の probe が Doc の値を出せます。
- 部品 1 個の時の `Addons.State` は `{ water = … }`、0 個の時は Unit です。どちらも試して組めました。生成器のテストに 0 個・1 個・2 個の 3 通りを入れてください。

---

### §10 の決めへの意見

1. **決め方（書き替え）**: 賛成。A が 2 回続けて無効になった時の扱いだけ足す。
2. **フォルダ名は今のまま**: 賛成（前と同じ）。
3. **見えない条件（書き替え）**: 賛成。ただし必須 2 のとおり、腕ごとの FGE_HOME を勧めに上げ、workspace.json と latest.json を網に入れる。deny と env は、どちらも人の了承が出てから。
4. **`--topics 3d` だけなら止める**: 賛成。
5. **デスクトップのセッション**: 賛成。
6. **段 1 を今（書き替え）**: 賛成。3〜4 時間は妥当です。mk/game.mk を直すので、engine の外のゲーム 1 本で `make lint` を確かめる条件があるのも良いです。
7. **ファイル名は段 2 で**: 賛成。
8. **重さの的を別の bench に分ける（新規）**: 賛成。(ii) の方が、一致を見る範囲の決まりが 1 つで済みます。名前の `web3d_stress` と `starter3d_addons` も、中身が読めて良いです。
9. **最初の Cmd を Warp と Play の 2 つ（新規）**: Warp は賛成、Play は別案です。必須 1(f) のとおり、音は withAudio と同じ前後の World の口にし、Cmd は Warp 1 つで始めるのを勧めます。

---

### refactor で引いた回数と、.flix に grep を使った所とその理由

- refactor は今回 19 回（3 回の合計 30 回）。
  - search ×6: ProbeRow・DriveRow・Flow.Table・PostStack.Stack・Scene3d.Scene3d ×2
  - show ×10: Flow.ProbeRow・Flow.DriveRow・Flow.Table・Flow.Probe・Resources.With・Scene3d.withSkySun・retro3d の E2e.table・Controls.loadDocs・Controls.docTable、ほか
  - outline ×3: retro3d の Main.flix・Res.flix、engine の Scene3d.flix
  - retro3d の search ×1: E2e.table
  - 索引を作り直さない `--cached` を多く使った。最初の search で engine_full と engine_web の索引作りが flixlint の終了コード 1 で失敗し、build/refactor/*.log が書かれた（ソースは変わっていない）。
- .flix に grep を使った所: 無し。
  - retro3d の `web/WebMain.flix`（17 行）は `cat` で丸ごと読んだ。src の外の入口ファイルで、効果の handler（WebFs.runFileRead）の並びを見るため。`refactor show WebMain.main` でも引けた。
  - `grep -E "alias…"` を掛けたのは outline の出力。
  - `git grep "flix_ge/engines"` は md の文字列を探した。
- Flix の形の確かめは scratchpad の addons_probe で `bin/flix check` を 2 回、1 本ずつ流した。

### 残したプロセス

0 です。途中の ps に見えた java は次の 3 つで、どれも私の物ではありません。
- PID 59577: worktree agent-a0822ad007851719c の export-web
- PID 61370: 同じ worktree の bench/scene3d の headless-run
- 前回の vrc_home の headless

私の flix check は 2 回とも終わったのを ps で確かめました。リポジトリのファイルは書き換えていません。scratchpad の addons_probe の src を書き替えただけです（`/private/tmp/claude-501/-Users-abab-Desktop-flix-game-engine/fdbbc1b6-b0e3-422c-a1d1-08cc0a4abdb1/scratchpad/addons_probe`）。