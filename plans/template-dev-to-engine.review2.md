# レビュー 2: template-dev-to-engine（計画 第 2 版）

レビュー役: opus（設計レビュー）。読むだけ（java・make・go は回していない・コードは直していない）。
.flix は `bin/fge refactor search/show/outline --cached` で 17 回引いた（engine 根の索引。テンプレートは索引が無く `--cached` が答えないので、
`Game.flix`・`E2e.flix`（3D）は Read で、`SceneRender.flix`・`FlowVideo.flix`・3D の `SceneRender.flix` は cat / sed で読んだ）。
.flix に grep したのは 2 回: `Game.flix` の `def app` を探そうとして hook に止められた 1 回（読み替えた）と、`engine_full/src/full/GpuShot.flix`・`VideoOut.flix` の
`pub def`・`App.Internal` の行（engine_full は refactor の索引に無い: 計画 4 節の事実どおり）。

## 点数: 79 / 100

レビュー 1 の必須 2 つ（Go・forbid の `render` 判定／A 案の型）はきちんと入り、spike も (a) 1 本に絞れた。表と確かめ方も厚くなった。
ただ第 2 版で足した口のうち **`Flow.Cli.playMain`・`vocabMain` は既にある `Flow.Cli.main`・`writeVocabOf` とほぼ同じ物**で、
**B 案の「ゲームが渡す物は倍率だけ」は今の pub の口では成り立たない**（view・字・非 AA が要る）。
もう 1 つ、**`src/dev/` へ E2e・Shots・Starts を入れて skipDirs に `dev` を足すと、出荷される App の中のコードから lint が外れる**。
この 3 つを直せば 85〜88 点。

---

## 段 1: レビュー 1 の指摘が入ったか

| # | 指摘 | 判定 | 補足 |
|---|---|---|---|
| 1 | Go 3 か所・forbid skipDirs 5 規則 | 入った | 表・相談事項 1・段 5a。ただし足し方に新しい穴（下の必須 3） |
| 2 | A 案の型（Scene・texInfo・cfg 上書き・design） | 入った | A 案は直った。B 案の書き方に新しい穴（必須 2） |
| 3 | 指紋の pub の読み手が無い | 入った | `App.getFingerprint` を足す形。名前に新しい穴（必須 4） |
| 4 | headless-run は宣言の行だけ見る | 入った | 0 節 8・7 節。3 節 167 行の「1 行」は宣言の行と読めるので可 |
| 5 | `*Of` の名前 | 入った | ただし `*Main` の兄弟との揃えに新しい穴（必須 1・任意 1） |
| 6 | tape の引数（題・probes・向き） | 半分 | TapeSpec を別 record にしたのは良い。B 案を取った時に `scene` 欄が残るかが書いていない |
| 7 | rules.flix の allowIn・appFiles・md5 の訂正 | 入った | |
| 8 | 段と見積もり | 入った | 18〜23 h。下の「見積もり」で配り直しを提案 |
| 9 | 確かめ方（アトラス diff・GPU の SHA・api-digest） | 入った | 5・5b・5c |
| 10 | engine_full_web の言い方・withScreenClear・DocSchemas・行数の数え方 | 入った | |
| — | 後の Doc 生成とのぶつかり（フォルダの役の表） | 入った | 問い 11 |

---

## 必須の直し

### 1. `Flow.Cli.playMain`・`vocabMain` は要らない（既にある口で E2e の 22 行は 2 行になる）

- `Flow.Cli.main(app)` = `ProcessEnv.exitWith(mainOf(app, ProcessEnv.snapshot()))`。
  今の `E2e.play` = `App.Headless.exitWith(playJob(App.Headless.requestFromProcess()))` で、`requestFromProcess` の env は `ProcessEnv.snapshot()`、
  `App.Headless.exitWith` は `ProcessEnv.exitWith` そのもの。**同じ動き**。
- `Flow.Cli.writeVocabOf(app)` は doc に「ゲームの E2e.vocab が呼ぶ」と書いてある既存の口（`discard vocabMainOf(app, snapshot)`。0 を返すので exit も同じ）。
- なので問い 4 で (a)（jobs を消す）を取るなら、E2e の入口は
  `pub def play(): Unit \ IO =` の次の行に `run { Flow.Cli.main(Game.app(…loadDocs…)) } with Fs.FileRead.runWithIO with Fs.FileWrite.runWithIO`（vocab も同じ）で済み、
  **Flow.Cli への追加は 0**。thunk（`loadApp`）が要るのは常駐の束（jobs）を残す時だけ（要求ごとに App を組み直すため）。
- 計画の「口の一覧 1」を「問い 4 が (b) の時だけ `Flow.Cli.jobs(module, loadApp)` を足す」に書き直し、段 1 の見積もりを減らす。相談事項 2 からも外れる。

### 2. B 案の「ゲームが渡す物は倍率だけ」は今の pub の口では成り立たない

- `App.buildFrame(app, design, base, world, toItems)` は **view（toItems）を呼ぶ側が渡す**。App が `withView` で持っている view を読む pub の口は無い。
  App の view で塗るのは `App.Internal.Paint.paintOnce`（GPU・GpuShot が使う）・`Paint.sceneItems`（Display・warnOnce が要る）の **Internal だけ**。
  → B 案は (i) Spec に `view` 欄を持つ（2D は `Resources.view(View.frame)` = Game.app に渡した物と同じ式を 2 回書く）か、
  (ii) ShotOut が `App.Internal.Paint` を呼ぶ（前例: engine_full の `GpuShot` が既に `App.Internal.Paint.paintOnce`・`freshTileCache` を呼んでいる）かを決める。
  推しは (ii)。前例があり、GPU と CPU が同じ App の view を通る（計画の目的どおり）。ただ「engine_full が Internal を呼ぶ」を layers の決まりとして良いかは人に確認する。
- 静的な層: `App.Internal.Paint.staticPausedItems(app, design, world)`（pub・Internal）が既にある。「静的な層を足す順は ShotOut が持つ」を、この関数で足すかを spike の項目 2 に名指しで書く。
- **字（ttf / FontAtlas）が Spec に無い**。今は `SceneRender.ttf()` = `"assets/PixelMplus10-Regular.ttf"` をゲームが持つ。project.json の `fonts`（default の path）から導くなら、その読み手（ProjectLoader 側）があるか spike で見る。無ければ Spec の欄。
- **2D の非 AA（`shapeAntialias = false`）は App から出ない**。B 案でも cfg の上書きの 1 欄（A 案の `cfg: RenderConfig -> RenderConfig`）は要る。B 案の Spec に入れて書く。
- **2D の背景**（`ThemeDoc.rec(res#theme)#bg`）: game-starter の Game.app は `withScreenClear` を呼んでいない（Main 側かも未確認）。spike 項目 4 は 3D だけを書いているので 2D も足す。App から出ないなら cfg の上書きで渡す。
- 場面の World: `App.buildStart(app, design, App.shotStartName(name), Map.empty())` が pub で既にある。計画の「App の shots（名前 → World を組む Start）から引く」をこの口の名指しに直す（新しい読み手は要らない）。

### 3. `src/dev/` に E2e・Shots・Starts を入れ、forbid の skipDirs に `dev` を足すと、出荷物の中のコードが lint から外れる

- E2e.table・E2e.fingerprint・Shots.worldOf・Starts.all は **Game.app に繋がっていて、実機・ブラウザ版の束に入る**（withFlow・withFingerprint・withStatusLine・withShots・withStarts）。
  今これらは src 直下なので `game-unsafe`・`game-unchecked-pure`・`clock-made-time` などに見られている（E2e・Shots は skip のパスで個別に外している所だけ外れる）。
  skipDirs に `dev` を足すと**フォルダごと全部外れる**。純粋さの検査が落ちるのは退化。
- 「Godot の addons/・Unity の Editor/ と同じ出荷物でない物の置き場」という根拠も合わない（Unity の Editor/ は build から外れる。ここの Shots・Starts・E2e は外れない）。名前 `dev` は読む人に「出荷しない」と読ませる。
- 直し方の選択肢（問い 10 に足す）:
  - (c) **出荷されない物（SceneRender・FlowVideo）だけを `src/render/` に残し**、E2e・Shots・Starts は src 直下のまま。Go・forbid・fontbake の直しは 0 件。docs の直しも大きく減る（段 5a が消え、5b が半分）。本体の見通しは Game.flix の配線と 3 ファイルが残る分だけ悪い。
  - (d) `src/dev/` にするが、skipDirs・Go に足すのは `render` と同じ扱いにしてよい物（SceneRender・FlowVideo）だけにし、E2e・Shots・Starts は lint に見られるままにする。skipDirs はフォルダ名なので、(d) は dev/ の下を更に `dev/render/` に分けるなどが要り、表が複雑になる。
  - 推し: **(c)**。この計画の主目的（共通の配線をエンジンへ寄せる）は置き場を動かさなくても達成できる。置き場の話は問い 11 の表と一緒に後の計画（src/gen/）で決める方が 2 回直さずに済む。
- fontbake の `DefaultDevDirs` も同じ: dev 扱いの字は「漏れても止めない」ので、E2e の probe の説明は今の「漏れたら止める」から緩む。

### 4. `App.getFingerprint` の名前と中身

- `get*` は「取り出すだけ」。これは**ゲームの関数（withFingerprint の `w -> String`）を world に当てて字を作る**ので取り出しではない。
- 返すのは「指紋の元の字」で、8 字の指紋（`Flow.fingerprintOf(text)`）ではない。`getFingerprint` は 8 字の方に読まれる（`writeShotRecord` の引数も「元の字」で、ハッシュは中で掛ける）。
- 推し: pub を足すなら `App.fingerprintTextOf(app, world): Option[String]`（`Flow.fingerprintOf(text)` と同じく「引数から作る値」の `*Of`・既存の `App.Internal.DevTools.fingerprintText` と同じ語）。
  あるいは必須 2 の (ii) を取るなら ShotOut も `App.Internal.RecFields.toolsOf` を Flow.Cli.fingerprintPart と同じに読めば **pub の追加は 0**。どちらにするか相談事項 2 に書く。

---

## 任意の直し

1. **`*Main` の揃え**: 既存は `main(app): Unit`（exit する）・`mainOf(app, env): Int32`・`vocabMainOf(app, env): Int32`。
   `ShotOut.oneMain(spec): Unit`・`allMain(spec): Unit` は `main` の形に合う。**`VideoOut.tapeMain(spec): Int32` は合わない**（Int32 を返すなら兄弟は `*MainOf(…, env)`）。
   `tapeMain(spec): Unit`（exit まで）にするか、`tapeMainOf(spec, env): Int32` にする。推し: 前者（入口の 1 行が `= VideoOut.tapeMain(spec())` で済む）。
2. `pub alias Spec[w]` は Flix では `pub type alias`。計画のコードの書き方だけ。
3. TapeSpec の `scene` 欄: 必須 2 (ii) を取ると ShotOut は scene が要らないが、tape は 3D で「後がけ無し + View.hud」なので App の view と違う。
   TapeSpec だけ `scene` を持つ（無ければ App の view）形に、B 案を取った時の書き方として 1 行足す。
4. `ShotOut.writeAll` が `List[String]` を返す: `VideoOut.writeTape` は `Result` を返す。今の `allShots` の型をそのまま持ち上げるので可だが、場面を組めない時（buildStart が Err）を黙って落とすか 1 行言うかを決める（error-handling の決まり: 既定値で続けたら 1 行言う）。
5. spike (a) の判定の決まりを書く: 「2D・3D の全場面の PNG がバイト一致 → B」「どちらかが一致しない → 差の画素数を出し、原因が cfg の上書きで消えるなら B + cfg 欄、消えなければ A」。2D だけ一致・3D 不一致の時に Spec を 2 つ持たない（1 つの形で両方を通す）と明記。
   spike で使い捨ての ShotOut を書く worktree は `make worktree-seed` から。java を回す担当になるので、同時に回す担当の数（2 本まで）に数える。
6. 0 節 6 の「7 つのテンプレートとも…同じ」は必須 1 により、E2e の共通部は**今すぐ全テンプレートで既存の口 2 行に置き換えられる**（engine の追加無し）。後の計画の見込み（約 -500）を書き直せる。

---

## 見積もり（18〜23 h の妥当さ）

- 段 0（spike (a)）: 2〜3 h は少し楽観。worktree-seed・2 本 × render-all の前後・使い捨ての ShotOut・2D の bg と字の確かめで **3〜4 h**。
- 段 1: 必須 1 で Flow.Cli の追加がほぼ消え、getFingerprint も (ii) なら消える → **0.5〜1 h**（E2e を既存の口へ直すのは段 3・4 に入る）。
- 段 5a: 必須 3 で (c) を取れば **0 h**。5b の docs も `src/render/` の案内が残るので約半分（2 h 前後）。
- 合計は (c) を取れば **13〜17 h**、`src/dev/` を取るなら今の 18〜23 h に lint の外れを直す分（+1〜2 h）。

---

## 問い 1〜11 への推し（レビュー 1 から変わった物に ★）

1. ★ 名前: `ShotOut` は良い。関数は `writeAll`・`oneMain`・`allMain`（`main` の形）。**Flow.Cli は足さない**（`main`・`writeVocabOf` が既にある。jobs を残す時だけ `Flow.Cli.jobs`）。`VideoOut.tapeMain` は Unit を返す形に。指紋の読み手は `getFingerprint` でなく `fingerprintTextOf`、または Internal で pub 0。
2. ★ A か B か: spike (a) を先に、は同じ。ただし B 案は「view は App から（Internal の Paint を呼ぶ）・字と cfg の上書きは Spec の欄」の形として spike する。判定の決まりは任意 5。
3. 入口の 1 行を残す: 変わらず残す。
4. 常駐: 変わらず (a) 消す。消すと Flow.Cli への追加が 0 になる利点が増えた。
5. Dev.app に分けない: 変わらず。
6. ★ rules.flix: 問い 10 で (c) を取れば `src/render/` の判定は今のままで直し 0（`appFiles` も今のまま）。直すのは `pub-no-caller` の allowIn の `Fn.*_jobs` 3 行だけ（2 本）。
7. README: 変わらずまとめてよい。(c) なら「src/render/ は描き出しの道具。遊びを直す時は読まない」の 1 行。
8. 初学者の足場: 変わらず。
9. probes・題: 変わらず (a) spec で受ける。
10. ★ 置き場: **(c) 出荷されない SceneRender・FlowVideo だけ `src/render/` に残し、E2e・Shots・Starts は src 直下**（必須 3）。`src/dev/` を取るなら lint から外れる範囲を SceneRender・FlowVideo に限る手当てが要る。
11. ★ フォルダの役の表: 良い考えだが**今回は決めない**で、後の src/gen/ の計画へ渡す（(c) なら今回は表に触る所が無い）。表を作る時は「出荷されるか」と「lint の規則の側か」を別の列にする（dev の失敗はこの 2 つを 1 つの名前にした所から来る）。
