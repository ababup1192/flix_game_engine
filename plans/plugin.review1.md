# plans/plugin.md 第 1 レビュー（2026-12-07・opus・読むだけ）

点数: **72 / 100**（80 点未満。下の「必ず直す」5 つを直して第 2 レビューへ）。
読んだ物: plugin.md・plugin.notes.md・plugin-structure-1207.README・templates-out（§1・§3 Plugin・§4・§6 段 7・8・§7）・novel-tape-plugins（§0・§8）・plugin-row-contract（§0・§2・§6・§7）・engine-skeleton-recipes §4・scope-guide §0・§2・§10・S0 のブランチ（go/internal/scopes・bin/lint-rules/scopes.json を git show）・docs/z-bands.md。
引いた物: `bin/fge refactor search|outline --cached` 13 回。refs は build/refactor/spans-resolved.refs.tsv を python で数えた。.flix に grep は打っていない。

## 良い所
- 前の計画の決め（Plugin・`plugins/`・写して 1 行足す・engine 拡張は相談）を優先し、食い違いを問いに出した。下書きを捨てた判断も正しい。
- 逆向き 1 件（Flow.vocabJson → Yarn.escape）を golden で固めてから直す順、Plugin 0 個の間は plannedOrigin の凍結だけが効く、という線は scope-guide §10.2・S0 と合う。
- 「新しい pub の前に今の口で足りるかを確かめる」を §4 の前提に置いた。

## 必ず直す（5 つ）

### M1. 問い 1 の推しが、自分で捨てた案と同じ形になっている（中の食い違い）
- 冒頭（5 行目）は「`plugins/talk` を層にする案」を捨てたと書くのに、問い 1 の推しは「plugins/talk は engine リポの層で、配る fpkg に入り、Mod 名はそのまま」で、捨てた案 B そのもの。
- 推しの中身は妥当（下の「問いの見立て」）。直すのは書き方: (1) 捨てた物は「talk も novel も同じ fpkg に入れる案」だったと書き直す (2) **Plugin に 2 つの種類が出来る**ことを仕様として書く。plugin.json に `"code": "engine" | "copy"`（名前は案）の欄を足し、`engine` の Plugin は `plugin add` が src を写さず guide の行・AGENTS の節・お題・開く scope だけを入れる、`copy` は skeleton §4.2 のまま写す。`plugin check`・`plugin list`・段 7 の受け口がこの欄を読むことも T2 の中身に入れる。
- 根拠も 1 行要る: skeleton §4.4 が fpkg を退けた理由は「部品がゲームの Res・World を参照できない・直せない」で、Yarn はゲームの型を参照しない読むだけの部品なので当たらない。§4.4 の 4 行目（engine_world の非 Internal の mod）の弱み「engine の pub が増える」も、Yarn 系の pub は今すでにあるので増えない。

### M2. RichText だけ talk へ出すと、2 件目の逆向き（UiDialog → RichText）が出来る
- refs（python で数えた）: RichText を呼ぶ engine の src は **UiDialog と Yarn**、UiTypewriter を呼ぶのは UiDialog だけ、UiDialog を呼ぶ src は 0。§3 の「逆向きは 1 件だけ」は UiDialog も talk へ出す時だけ成り立つ。
- S0 の scopes.json の `plannedOrigin.talk.mods` は Yarn・YarnRunner・YarnCommands・YarnCommands.Param・YarnStorage の 5 本で、**RichText が入っていない**。決定済みの RichText が凍結の外にある。
- 新しく分かった数（UiDialog・UiTypewriter の使い手は game-starter 2D・3D で 0、使うのは rpg・sound-novel・retro3d＝全部 talk の子か別リポへ出る物）で決められる: **UiDialog・UiTypewriter は talk へ**。§1 の「未定」と §6 の「やらない」を直し、`plannedOrigin.talk` に RichText・UiDialog・UiTypewriter を足す（frozenRefs は Flow→Yarn の 1 のまま）。「約 5 Mod」は scope-guide §10.3 と同じ約 8 Mod に、digest の行数も数え直す。retro3d・rpg は別リポで Mod 名そのまま動く（M1 の engine 同梱が前提）ことも 1 行書く。

### M3. §4 の「要る口（案）」が engine の pub と骨組み（生成器）の口を混ぜている
- plugin-row-contract §6 は「engine 拡張は要らない（骨組みの Ctx・生成器・部品側の型だけ）」、skeleton §4.1 は「App の with* は束ねずに差し替えるので、部品のまとめは生成ファイル `Plugins.flix` が骨組みの中でやる」と決めている。§4 の案の多くは「骨組みが合成する」で、これは engine の pub ではなく **2D 骨組み＋生成器の口**。templates-out §4 の「要」は「pub が要る見込み」の仮の印で、今回それを確かめる段のはず。
- #5 の代替 (b)「withView を Plugin が 1 回だけ包む」は Plugin が App を触る形で、row-contract §7（部品が `App -> App` を掛けない）と食い違う。消す。
- 表の列を「engine の pub」「2D 骨組み＋生成器の口」「novel の中で自前」の 3 つに分け直す。今ある口で見た見立て（outline・docs/z-bands.md で確かめた）:
  - #5: `App.withView`・`withHudView`＋ゲームの `ZOrder.flix` の `SortingLayer`（z-bands.md の「画面全体の層（場面・会話・確認…）はゲーム側」）。骨組みの `draws`・`hud` の口（skeleton §4.1 の表）で足りる見込み → engine 0。
  - #8: skeleton の Ctx に入力の欄（§4.1「Ctx は位置・向き・入力・dt・時刻」）。consumed の旗は骨組みの口 → engine 0。
  - #9: 骨組みが `App.withMixer` を 1 回呼び、生成器が Plugin のチャンネル宣言を束ねる。代替 (a)「novel が withMixer を呼ぶ」は Plugin が App を触る形なので消す。
  - #13: `Clock.Pace`・`Run.Scaled`・`Run.Paused`・`Clock.withSlow` がある。倍率を戻す値は骨組みの口 → engine 0 の見込み。
  - #16: `Save`・`SaveKey`＋骨組みの save の束ね。#17: 骨組みの `Cmd`（命令は骨組みが持つ・row-contract）か画面 enum。#21: `App.withBackgroundLoad`・`withLoadGate`・skeleton の `preload*` の一覧。
- 結論の書き方: 「engine の pub は 0 の見込み。足りないと分かった物だけ相談」。骨組みの口を足すのは engine 拡張ではないが、7 口が増えるので人へ一覧で見せる。

### M4. 2D の受け口が段に無い（novel は 2D）
- T2 = 段 7 は「3D 骨組みへ受け口を足す」（templates-out 段 7）。templates-out §7 #13 は「7 口は 3D の口・2D の口は別に一覧」と送っている。novel が乗るのは 2D の game-starter なので、**2D 骨組みの受け口（生成器の 2D の口・`bench/starter2d_plugins` か同じ的）**の段と見積が無い。
- T2b（2D の受け口）を足し、M3 で決まった口をここで作る。見込みは T2 の作りを流用して 6〜10 h（推測）程度。T4 の 35〜45 h に含めるならそう書く。

### M5. talk の宣言例が S0 の検査で止まる・宣言の置き場がつながっていない
- S0 の scopes.json の scopes は `core・3d・2d-pixel・web・tools` だけ。`CheckPlugins` は知らない scope 名を止めるので、§2 の `talk: uses ["ui","audio-time"]` は止まる（scope-guide §2.1 で ui・audio-time は core にまとめた。§10.1 の例が古いまま残っている）。talk は `"uses": []` にする。
- S0 の `PluginDecl` は name・uses・requires だけで、`summary`・`engine` の欄が無く、読む元は scopes.json の `plugins` 配列。§2 の「scope-guide §10.1 と同じ形」「plugins/<名前>/plugin.json」とつなぐには、(a) T2 で `plugins/*/plugin.json` を集めて Manifest.Plugins に入れる (b) PluginDecl に summary・engine（と M1 の code）を足す、を T2 の中身に書く。ファイル名は addon.json を plugin.json に読み替えた 1 本だと明記する。

## あれば良い
1. 問い 3 の検査の範囲: refs の索引は engine の src・test だけ。`copy` の Plugin は写した先（ゲーム・bench）で動くので、兄弟・親→子の検査は bench の索引（`Plugin.Novel.*` → `Plugin.Rpg.*` を Mod の頭で数える）で流すと書く。engine 側の plugins/ の中だけを見る検査では写した後のゲームは守れない。
2. 問い 2 の理由: 「先に動かすと layers の例外が要る」は弱い（層を正しく足すのは例外ではない）。理由は「plugin.json を読む物・guide と AGENTS の差し込み・M1 の code 欄は段 7 が作るので、先に動かすと置き場だけ動いて入れる・外すが無い。置き場を 2 回動かしうる」の方が通る。推しの向きはそのまま。
3. T1 の JsonCodec: engine/core/src/JsonCodec.flix は索引の後に足したファイルで `--cached` では引けない（search 0 件）。文字列を逃がす口が既にあるかは T1 の頭に索引を作り直して確かめる。`FrameDiagnostics` にも JSON の逃がしのテスト（testToJsonEscapesControlCharsAndKeepsJapanese）があり、写しが 3 つ目にならないかも見る。
4. 門: T3 に `bin/fge scope check`（出した後は plannedOrigin を origin `plugin:talk` へ・frozenRefs 0）と「game-starter 2D・3D の配る wasm が増えない」を足す。T4 の「付（テープ）」は novel-tape-plugins S5 の後なので順を書く。
5. 問い 1 の novel の名前: Flix の決まり（skeleton §4.1 の 1・2）で写す Mod は `Plugin.Novel.*` の下に置くしかなく、骨組みの `World` とはぶつからない。今の sound-novel-starter は別リポへ名前そのまま出る。「T4 の入口で決める」は「決まっている」に直せる。

## 問いの見立て
- **問い 1**（talk は同梱・名前そのまま／novel は写す）: 推しは妥当。「Mod 名を変えない」とは talk 側で合い、novel 側は engine の Mod でないので当たらない（今の novel の Mod はテンプレートの物）。写す形（shadcn）とは、「写すのはゲームが直す前提の部品・talk は読むだけのライブラリ」という線で両立する。ただし M1 のとおり「Plugin が 2 種類ある」を仕様に書き、人の決め「名前は Plugin に統一」の下で 2 種類を持つことを人に確かめる。
- **問い 2**（受け口の前に talk を出さない）: 推しは妥当。理由は「あれば良い 2」に差し替え。T1 と plannedOrigin の足し（M2）は先にやってよい。
- **問い 3**（検査で守る）: 推しは妥当。novel-tape-plugins §8 の送りと scope-guide §10.2 に合う。範囲は「あれば良い 1」。

## 段と見積
- T0 3 h・T1 2 h は妥当（T1 の「使い手を数える」は今回の数で済んだので 0.5 h ほど縮む）。
- T3 6〜8 h: layers.json・LAYER_PKGS・engine_full の symlink・stage-engine.json・digest・テスト・docs・agents-pack の 8 か所で、UiDialog・UiTypewriter が加わる分 +1 h を見込む。
- 抜け: M4 の 2D 受け口（6〜10 h・推測）。T4 の 35〜45 h は templates-out の推測の写しで、M3 の結果（engine 0 か）で幅が変わる旨を書く。
