# render-item-exhaustive レビュー 1（2026-12-06・main 96e01501e）

対象: `plans/render-item-exhaustive.md`・`plans/render-item-exhaustive.notes.md`。読むだけ（コードは直していない）。

## 点: 72 / 100

数（134・122・src 57 の内訳 M17・G3・K24・S8・F5）は `match-sites Render.Item --catch-all` で取り直して合っていた。
「分けてから腕を書く」の順と、pub を Render に残して転送する形も決まりに合う。
減点は、層の役の取り違え（`app` ではなく `drawing`）、`expand-wildcard` で書き出せる所の見込み違い（M17 は全部手で書く）、
描き出しの確かめ方（テンプレは fpkg 越しに engine を引く）、Clipped の腕を一律 `bug!` にする決め、K の分け方が粗い所。

### 抜き取りで読んだ所（`bin/fge refactor show`）

| def | 計画の分類 | 読んだ結果 |
|---|---|---|
| Render.leafOf・onLeaf・unwrapClip・overClipRects | S | 合う。`Clipped` を剥がすだけで、種類が増えても変わらない |
| Render.fade・turned・snapped | M | 合う。`onLeaf` の中なので Clipped は届かない |
| Render.withParamsItem・snapItemAt | M | Clipped の腕を自分で持つ（`onLeaf` を通らない）。全腕にしても Clipped は再帰のまま |
| Light.tintHalo | M | `onLeaf` を通らない。呼び手 2 つ（singleLightItems・multiLightItems）は Sprite しか渡さないが、型は Clipped も通す |
| Render.atCenter・anchorOf・rotatedAroundAll | G | 合う。`leafOf(item)` で当てるので Clipped は来ない |
| Render.glyphFingerprint・drawScenes3d・surfaceZShared | K（外側は S） | 合う。毎コマ全 item を回す |
| SpecFacts.drawShadersBy | K（外側は S） | 合う。中は「Shader だけ拾う」 |
| MultiMeshItem.scanItem | K | Poly・Scene3d が `_` に落ちるのは**意図どおり**。`partitionMultiMeshes` の doc に「Poly・Scene3d は別の列で群れの後ろに来るので落とさない」とある |
| Extract.pushPlain・pushPlaced・toDrawablesAtlas | F | 合う。落ちる先が網羅の `Render.toDrawables`。pushPlaced は WhyNot（8000 バイト）どおり腕を増やさない方がよい |
| Extract.regionTextureNames | F | 速い道ではなく「sourceRect を持つ種類」を集める問い合わせ。新しい種類が漏れうる（計画も気づいている）。F ではなく K |

## 必須の直し

**M1. 層の役は `app` ではなく `drawing`。** `bin/lint-rules/layers.json` の rules で engine_world の頭 `Render`・`Light`・`Sorting` は `drawing`、`App`・`Annotate` は `app`、`Ui` は `ui`（docs/layers.md の表も drawing に Render を載せている）。
第 6 節・第 9 節の「`app` に入る見込み」を `drawing` へ直す。heads の規則は `Render/Internal/*.flix` も覆うので、`layers add` は要らない見込み。
段 1 の終わりに `bin/fge layers cover` と `layers check` で「規則が覆う・例外を足さない」を確かめる、と書く。

**M2. `expand-wildcard` が書き出せるのは src の 57 のうち 29。残る 28 は「fix（人へ回す）」。** dry-run の結果（`build/refactor/last-expand-wildcard.txt`）:
M17 は**全部** fix（`case other => other` は束ねた変数を本体で使うので書き出さない）。S の 7（leafOf・onLeaf・overClipRects・unwrapClip・onLeafIO・glyphFingerprint と drawShadersBy の外側）、F の 2（pushPlaced・toDrawablesAtlas）、stripItem、assetNames（tuple の中）も fix。
書き出す 29 は G3・K の大半と、外したい S の 1（SortingLayer.clipOf）・F の 3（regionTextureNames・pushPlainAtlas・pushPlain）。
直す所: 段 3 は「M17 は手で書く（約 17 × 5 腕）」と書き、見積もりを見直す（1.5 h では足りない見込み）。
`--skip` は file:line しか取らず、src だけに絞る旗も無い。test の 65 を skip で外すのは現実的でない。「`--apply` の後に `git checkout -- engine_world/test` で test の書き換えを戻し、`refactor verify` を流し直す」か、src に絞る旗を道具に足すかを決めて書く。

**M3. 描き出しの確かめ方を直す。**
- テンプレは `github:ababup1192/flix_game_engine` の fpkg を引くので、engine を直した後に `make sync-engine-full`（`bin/check-fpkg-fresh.sh` が古さを止める）をしないと、テンプレの絵は前の engine のまま。今の手順だと SHA が変わらず、誤って「同じ」と読む。
- 自前の SHA 一覧を作らず、今ある口を使う。各テンプレの `reference/SHA256SUMS.txt` に `make reference-check`（増えた・減った絵も落とす）か、`make baseline-check SHOTS_CHECK=1 ONLY_2D=1`。基準とは段 0 で一度合わせる（前から落ちる場面は段 0 で控える）。
- `sync-engine-full` は置き場（fpkg-store）とテンプレへ配る。ノイズの shader の担当が同時に worktree で配ると、置き場で混ざらないか段 0 で確かめる（同じ置き場を書くなら順番にする）。
- 新しい子のファイルには、根の `src/engine_world/Render/Internal/` に加えて `engine_full/src` の symlink も要る（84bee35ad は根の入れ漏れを直したコミットで、engine_full 側は別に作られている）。`make sync-root-src-missing` と `make sync-engine-full` で張り、両方を git add する（`precommit-local` が入れ忘れを止める）。

**M4. Clipped の腕は一律 `bug!` にしない。** `bug!` にしてよいのは、Clipped を剥がした値で当てる所だけ: `onLeaf` の中（fade・turned など）、`leafOf(item)` で当てる所（atCenter・anchorOf・rotatedAroundAll）、`unwrapClip` の後（glyphFingerprint の内側・surfaceZShared など）。
withParamsItem と snapItemAt は Clipped の再帰の腕を持つので、そのまま残す。Light.tintHalo は剥がさないので、Clipped は素通し（`=> item`）にする。`bug!` にすると、ゲームが Clipped を渡した時に落ちるようになって挙動が変わる。
第 10 節を def ごとの表（「Clipped が届くか・腕の中身」）に直す。

**M5. K24 を 2 つに分ける。分けた上で、毎コマの道の速さの心配を小さくする。**
- K1 は性質を聞く問い合わせ（assetNames・missingGlyphs・surfaceZShared・multiMeshCountsOf・scanItem・passReadNames・glyphFingerprint・regionTextureNames（F から移す））。新しい種類が当てはまりうるので**全腕にする**価値が高い。
- K2 は「1 つの種類だけ拾う」もの（scenesOfItem×2・sceneIn・sceneInputsIn・drawScenes3d×2・withoutScenes3d・shaderSurfaces・withoutShaders・drawShadersBy の内側・isGroup・fastOf・named3d・world3dReadersWith・missingParamsWith ほか）。新しい種類は定義の上で「その種類ではない」ので、全腕にしても書く中身は毎回 `None`・`acc` で、決めることが無い。
- K2 は、`Render` に非 pub で網羅の取り出しを置くとよい（`asShader(item): Option[..]`・`asScene3d`・`asMultiMesh2d`。種類が増えたら直すのはここ 1 か所）。各所は Option を見るだけにすれば catch-all が型から消え、lint の表も増えない。毎コマの道（drawScenes3d・withoutShaders・drawShadersBy）はほとんど K2 なので、腕が増えてメソッドが大きくなる心配もほぼ無くなる。
  取り出しの関数を `@DontInline` にしない、`Some` を作る割り当てを bench で見る、の 2 つは段 4 で確かめる。割り当てが目に見えるなら、K2 は理由つきで「残す」に移す。
- どちらにするにしても、分け方を第 3 節の表に足して、段 4 の見積もりを直す。

**M6. 重複の寄せ先（第 3.2 節・決めごとの 4）は `Render.Internal.<役>` にできない。** zMapped は App（役 app）と UiRender（役 ui）、scenesOfItem は App.Internal.AutoPreload と FreeCamera3d（役 app）から呼ばれる。別の役から `Render.Internal` を引くと L6（別の役の Internal を引く参照）が増える。今の凍結は `internalEdges` で app→drawing が 22。増えると layers check が落ち、例外を足さない決まりとぶつかる。
寄せるなら、寄せ先は `Render` の新しい pub になる（engine の拡張なので相談が要る）か、寄せるのは同じ役どうし（SortingLayer と PostStack.Internal.Passes）だけにする。「ゲームから見える名前は増えない」と書いた所を直す。

**M7. spike の未確認 3 つは、もう答えが出ている。計画へ書き戻す。**
- 子のモジュールから親の非 pub を呼べるか → 呼べる。今の `Render.Internal.MultiMeshItem`・`SpecFacts` が非 pub の `Render.leafOf`・`Render.unwrapClip` を呼んで型検査を通っている。逆向き（親から子の非 pub）は呼べないので、子は pub にする（計画どおり）。
- or-pattern → Flix 0.80 には無い。コンパイラの TypedAst の Pattern は Wild・Var・Cst・Tag・Tuple・Record・Error だけ。素通しの腕は種類ごとに 1 行書く前提で正しい。
- scanItem の Poly・Scene3d → 意図どおり（上の表）。決めごとの 5 は「人に聞く」から外して、腕に WhyNot を 1 行（「別の列で群れの後ろに描くので待ちを落とさない」）書くだけにする。

## 任意

- **S1. 数の門を先に入れる（数十分で済む）。** `match-sites` には今でも `--max N`（数が N を超えたら終了コード 1）がある。src だけに絞れれば、段 0 で `precommit.json` に「src の catch-all ≤ 57」を足し、段ごとに N を下げられる。直している間に数が増えないことと、どこまで進んだかの目安が両方取れる。第 7.3 節の「先に lint を入れる利点は 1 つ」への安い答えになる。test を含めると、test を書く人が `case _ => None` で止まるので、src に絞る旗が要る（今は test が「test」でなく「ほか 65」と出るので、判定はパスで行う）。
- **S2. lint は新しいコマンドでなく、`refactor match-sites` の `--check <json>` として足す方が安い。** 索引を読む所・def の名前を引く所がもうある。キーは `Mod.def` だけにする（ファイルを含めると、def を別のファイルへ動かしただけで止まる。Mod 名は一意）。理由の欄の空は JSON の読み込みで常に止める（差分の行で見るより簡単）。コミット時は `layers` の後に流し、`layers` が作り直した索引（中身のハッシュで新しいか決める・0b7d1af12）を使い回す。走らせる条件は engine 4 パッケージの src の .flix。
- **S3. Light.tintHalo** は呼び手が Sprite しか渡さない。Sprite の record を受ける形にすれば match そのものが消える（7 腕の素通しを書かずに済む）。
- **S4. 名前。** `Modify` は動詞なので、他の mod 名に合わせて名詞の `Modifiers`（Blender などの modifier）がよい。`PassPlan` は Render の型 `Render.PassPlan` と同じ名前になり、Render の中で `PassPlan.x` と書くと型と mod のどちらか読み違えやすい。`Passes` は PostStack.Internal.Passes とかぶる。`PassPlanning` か、計画どおり `PassPlan` にして mod は常にフル名で書く、のどちらかを決める。`Inspect` は通じる（`Query` は Bevy の ECS と意味がぶつかるので避けて正解）。
- **S5. G3 と turnedAll・rotatedAroundAll・anchorOf を Render と Modify のどちらへ置くか**を第 6 節の表で決めておく（atCenter は Render に残すと書いてあるが、他の 2 つが書いていない）。
- **S6. bench の「3%」** は bench の揺れより小さいかもしれない。前後を 3 回ずつ流して中央値で比べる、基準は `bench/sprite_stress/RESULTS.md` の見方に合わせる、と書く。
- **S7. 毎コマの道で腕を全部書く時は、数の多い種類（Sprite・Box）を先に並べる。** `_` の時より型の判定が 1〜2 回増えるだけなので、遅くなるとしても小さい。
- **S8.** F の行の「pushClipped の内側 1 もここ」は、pushClipped が網羅済み（3.2 節）なので食い違って見える。消すか、何を指すかを書く。
- **S9.** 段 2 は 650 行ほどを動かすだけのコミット。`git log --follow` が効かなくなるので、コミットのメッセージに「動かしただけ・腕は触らない」と、移した def の一覧を残す。

## 「決めてほしいこと」8 つへの意見

1. **順序**: 直しを先にするのは賛成。ただし lint を全部後に回さず、S1 の数の門（数十分）を段 0 に入れる。表つきの本番の lint は直した後（表は 13 行より減る見込み・M5）。
2. **lint を作るか**: 作る。ただし S2 の形（match-sites の `--check`・キーは `Mod.def`）で。3〜4 h より安くなる見込み。
3. **速さが落ちたら「残す」へ移す**: 賛成。決める時の 3% は揺れを測ってから（S6）。M5 で K2 を取り出し関数へ寄せれば、毎コマの道で全腕にする所はほとんど残らない。
4. **重複の寄せ**: 寄せること自体は賛成。ただし寄せ先が `Render.Internal` だと L6 が増える（M6）。同じ役の中だけ寄せるか、`Render` に新しい pub を置くなら engine の拡張として相談する。別の計画にする。
5. **scanItem**: 今のまま、数えない。もう doc に理由がある（M7）。人に聞かなくてよい。
6. **test の 65 は残す**: 賛成。lint もパスで src に絞る（S1）。
7. **sound-novel-starter は触らない**: 賛成（触るテンプレは game-starter 2D・3D だけの決まり）。
8. **名前**: 3 つに分けるのは賛成。名前は `Modifiers`・`Inspect` と、`PassPlan` は型と同じ名前になる点を決める（S4）。`Make` を今回分けないのも賛成。

## 調べの記録

- refactor を引いた回数: match-sites 1・show 約 20（--cached）・usages 1（Light.tintHalo）・expand-wildcard の dry-run 1。
- .flix に grep は使っていない（Makefile・layers.json・docs・Go のソースと、flix.jar の中のクラス名の一覧だけ grep した）。
