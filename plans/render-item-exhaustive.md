# Render.Item の match を網羅へ（case を足したら型で止める）・Render.flix を役ごとに分ける（第 2 版）

調べた日: 2026-12-06（main 96e01501e）。計画だけ。コードは直していない。調べの結論と未確認は `plans/render-item-exhaustive.notes.md`。
第 2 版: `plans/render-item-exhaustive.review1.md`（72 点）の必須 M1〜M7 を全部直し、任意 S1・S2・S4 を入れ、他の S は第 13 節に入れる・入れない理由を書いた。
元: `plans/code-audit.md` の 3 行目・`plans/code-audit.ext.md` の 5 行目。

## 1. 目的

`Render.Item`（8 case: Sprite・Text・Box・Poly・Clipped・Shader・Scene3d・MultiMesh2d）の match の多くが「その他」の腕で受けるので、
case を足してもコンパイルが止まらず、静かに描かれない・数えられない。
直近の MultiMesh2d の追加がその例: 足した時に 20 か所ほどへ `case Item.MultiMesh2d(_) => <_ と同じ>` を手で足した（型は止めず、探して足した）。

目標は 3 つ。
1. src の match は、全 case を見るべき所は腕を全部書く（case を足したらコンパイルが止まる）。1 つの種類だけ拾う所は、網羅の取り出しを 1 か所に置いて match を消す（第 3 節 K2）。
2. 残してよい所は理由つきの表にし、増えないように `refactor match-sites --check` で止める（第 7 節）。
3. Render.flix（1200 行・行数の上限ちょうど）を役ごとの子のモジュール（`Render.Internal.<役>`）へ分ける。

## 2. 今の数（取り直した）

`bin/fge refactor match-sites Render.Item`:

| | 数 |
|---|---|
| match の全部 | **134**（37 ファイル。元の調べの 131・35 ファイルから増えた） |
| うち `_`・変数の腕を持つ物（catch-all） | **122**（元は 119）。tuple の中で当てる物 6 を含む |
| 腕が全 case の物（網羅済み） | 12 |
| src | 67（catch-all 57・網羅 10） |
| test | 67（catch-all 65・網羅 2） |

使う道具: `match-sites <Enum> [--catch-all] [--all] [--max N]`（位置・腕の数・`_` と変数の腕。`--max N` は数が N を超えたら終了コード 1）・
`expand-wildcard --enum <Enum> [--apply] [--skip file:line]`（`case _ =>` を残りの case へ書き出す。`--apply` で書いて `verify` を流し、落ちたら戻す）。

**expand-wildcard が書き出せるのは src の 57 のうち 29**（dry-run: `build/refactor/last-expand-wildcard.txt`）。残る **28 は手で書く**（fix＝人へ回す）:
M の 17 は全部手（`case other => other` が束ねた変数を本体で使うので書き出さない）・S の 7・F の 2・stripItem・assetNames（tuple の中）。
書き出せる 29 は G3・K の大半と、外したい S の 1（SortingLayer.clipOf）・F の 3。

## 3. 分類の表

### 3.1 src の catch-all 57 か所

| 型 | 内容 | 数 | 場所 | 扱い |
|---|---|---|---|---|
| M 修飾（modifier） | 一部の種類にだけ効き、残りは素通し（`case other => other`） | 17 | Render.flix: withParamsItem・rounded・fade・blended・snapped・snapItemAt・tinted・masked・squashedY・boxAsPoly・turned・outline・outlineA・striped・checker（15）／ Light.tintHalo／ PassReads.renameReads | **腕を全部書く（手・約 17 × 5 腕）**。Clipped の腕は第 10 節の表どおり（一律 `bug!` にしない） |
| G 向き・置き場 | 種類で置き場の決め方が違う | 3 | Render.atCenter・anchorOf・rotatedAroundAll | **腕を全部書く**（書き出せる）。Shader・Scene3d・MultiMesh2d の扱いが今は `_` に混ざっている |
| K1 性質を聞く問い合わせ | 種類ごとに答えが違いうる（`case _ => acc / Nil / false`） | 8 | Render: glyphFingerprint の中・assetNames・missingGlyphs・surfaceZShared・multiMeshCountsOf／ MultiMeshItem.scanItem／ PassReads.passReadNames／ Extract.regionTextureNames（F から移した: 「sourceRect を持つ種類」を集めるので新しい種類が漏れうる） | **腕を全部書く**。新しい種類が当てはまりうるので価値が高い。scanItem の Poly・Scene3d は意図どおり（別の列で群れの後ろに描くので待ちを落とさない。`partitionMultiMeshes` の doc）→ 腕に WhyNot を 1 行書く |
| K2 1 つの種類だけ拾う | 「その種類ではない」なら毎回 `None`・`acc`・素通しで、決めることが無い | 17 | Render: shaderSurfaces・withoutShaders・drawScenes3d×2・withoutScenes3d／ SpecFacts: drawShadersBy の中・missingParamsWith ほか 3／ MultiMeshItem: isGroup・fastOf／ Annotate.named3d／ Scene3d を拾う 6（AutoPreload.scenesOfItem・stripItem、FreeCamera3d.scenesOfItem・mapItem、Passes.sceneIn・sceneInputsIn）／ world3dReadersWith ほか | **Render の子の中の 10 か所だけ取り出しへ寄せる**（review2 M1）: `Render` に**非 pub**で網羅の `asShader`・`asScene3d`・`asMultiMesh2d`（`Item -> Option[…]`）を置き、子の中の 10（shaderSurfaces・withoutShaders・drawScenes3d の中・withoutScenes3d・SpecFacts の 3・MultiMeshItem の 2）は Option を見るだけにする。非 pub でも子のモジュールは親の非 pub を呼べる（M7）。**子の外の 7**（AutoPreload 2・FreeCamera3d 2・PostStack.Internal.Passes 2・Annotate.named3d）は Render の子でなく非 pub を呼べず、新しい pub も足さないので**全腕を書く**（1 か所 5 行ほど・Clipped の再帰の腕は今のまま） |
| S Clipped 判定だけ | 「Clipped か、それ以外か」の 2 択 | 8 | leafOf・onLeaf・overClipRects・unwrapClip・SortingLayer.clipOf・PassReads.onLeafIO・glyphFingerprint の外側・drawShadersBy の外側 | **残す**（理由つきの表へ）。種類が増えても Clipped の扱いは変わらない |
| F 速い道 | 数の多い 1〜2 種類だけ先に済ませ、残りは網羅済みの `toDrawables` へ落とす | 4 | Extract: pushPlainAtlas・pushPlain・pushPlaced・toDrawablesAtlas | **残す**。落ちる先が網羅。pushPlaced は 8000 バイト（JIT）の WhyNot があり腕を増やさない |
| 合計 | | **57** | | 腕を全部書く 35（M17＋G3＋K1 8＋K2 の子の外 7）・取り出しへ寄せる 10（K2 の子の中）・残す 12（S8＋F4）。drawScenes3d の外側の match は unwrapClip の WhyNot で取り出しでは消えないので S へ足して表は 13 |

### 3.2 src の網羅済み 10 か所（直さない）

Render.zOf・scaled・toDrawables・Silhouette.of・Annotate.itemAabb・hitOf・App.zMapped・SortingLayer.zMapped・UiRender.zMapped・Extract.pushClipped（`(leaf, clip)` の tuple で当て、Poly 以外は `other` へ落ちる網羅済みの形。第 3.1 節の F とは別）。
気づき: zMapped が 3 か所（App は役 app・SortingLayer は drawing・UiRender は ui）、scenesOfItem が 3 か所（AutoPreload・FreeCamera3d・Passes.sceneIn）にある。
**この計画では寄せない**（M6）: 別の役から `Render.Internal` を引くと layers の L6（別の役の Internal を引く参照・今の凍結は app→drawing 22）が増え、例外を足さない決まりとぶつかる。
寄せるなら (a) 同じ役の中だけ（別の計画）、(b) `Render` の新しい pub（engine の拡張＝第 12 節の「人に相談」）のどちらか。K2 の取り出し（非 pub）を入れると scenesOfItem 3 つは「Option を見る」だけになり、重複はかなり減る。

### 3.3 test の 67 か所（直さない）

65 が `case Item.X(v) => Some(..)  case _ => None` の取り出し。新しい種類が増えてもこのテストは直す理由が無く、腕を全部書かせると足すたびにテスト 65 か所が赤くなる。**残す**。lint の対象は src だけ（パスで判定）。
網羅の 2 か所（TestRender.colorsOf・alphaOf）はそのまま。5 腕の kindOf 系は優先が低い。

## 4. 他の package・テンプレートへの波及

- engine_tools・render_gl・engine（core）・Main.flix: `Render.Item` の match も参照も **0**。
- engine_web: 0。engine_full: grep で 1 ファイル（索引は作れず）。bench: 4 ファイルが Item を組み立てるだけ（match は未確認・段 0）。
- テンプレート（索引が作れないので grep。理由は notes）: game-starter 0・game-starter-3d 0・hd2d・rpg・tidepool 0・retro3d 1 ファイル（組み立てだけ）・**sound-novel-starter 10 ファイル**（test 中心・約 45 行）。
  この計画は enum と pub の API を変えないので、**テンプレートのソースは 1 行も直さない**（直すのは game-starter・game-starter-3d だけの決まり。sound-novel も触らない）。
  ただし**確かめの段ではテンプレの絵を使う**ので、engine を fpkg で配り直す手順が要る（第 8 節）。

## 5. 直し方（段ごと・1 段 1 コミット）

順序の理由: 腕を全部書くと Render.flix は +200〜250 行になり**上限 1200 を超える**。先に分ける（段 1〜2）→ 腕を書く（段 3〜）。
各段の頭で `make worktree-seed WT=<worktree>`。java・go・make を回す担当は同時に 2 本まで。

### 各段の共通の終わり（M3）
engine のソースを変えた段は、毎回この順で確かめる（上から。1 つでも違えば入れる前に止めて報告）。
1. `make sync-root-src-missing`（根の `src/` の symlink）→ 新しいファイルを足した段は `engine_full/src` の symlink も張る（`make sync-engine-full` が張る）。**両方を `git add`**（precommit-local が入れ忘れを止める）。
2. `make sync-engine-full`（engine_full を型検査・build-pkg し、置き場（fpkg-store）とテンプレへ配る）。これを飛ばすと、テンプレは前の engine のままで絵が変わらず、「同じ」と誤って読む。
3. 絵: game-starter・game-starter-3d で `make reference-check`（各テンプレの `reference/SHA256SUMS.txt` と比べる。増えた・減った絵も落とす）。補助に `make baseline-check SHOTS_CHECK=1 ONLY_2D=1`。**自前の SHA 一覧は作らない**。前から落ちる場面は段 0 で控え、それ以外が 0 であること。
4. `make test-engine_world`（TestClip・TestRender・TestPostStack・TestRenderMultiMesh2d・TestRenderScene3d を含む）。段 1〜2 の後は `make test-engine_tools`・`make test-render_gl`。
5. `bin/fge layers cover`・`layers check`（役の規則が新しいファイルを覆う・例外を足さない）・`make lint ONLY=max-lines`。
6. `match-sites Render.Item --max N`（N は段ごとに下げる・下の表）。
全量の検証はリリース前の 1 回だけ。

### 段

| 段 | 内容 | 大きさ |
|---|---|---|
| 0 | 準備（コミットは 1: 数の門）。(a) **数の門（S1）**: src だけを数える旗を `match-sites` に足し（Go の小さな追加・engine の拡張ではない）、`precommit.json` に「src の catch-all ≤ 57」を足す。段ごとに N を下げる（段 3 の後 37・段 4 の後 13 の見込み）。(b) 基準: 各テンプレで `make reference-check` を今の main で流し、前から落ちる場面を控える。(c) 置き場: `sync-engine-full` がノイズ hash の担当の同時の配り（fpkg-store）と混ざらないか確かめ、混ざるなら順番にする。(d) spike（M7 で答えが出た物は書き戻すだけ）: 子から親の非 pub は呼べる（MultiMeshItem・SpecFacts が呼んでいる）・Flix 0.80 に or-pattern は無い（素通しの腕は種類ごとに 1 行）・scanItem の Poly・Scene3d は意図どおり。残る spike: `--skip` の使い方・`match-sites --max` の数え方・bench 4 ファイルの match・bench の揺れ（第 8 節） | 1.5 h |
| 1 | `Render.Internal.PassPlanning` へ Pass 周りの def を移す（blit・blitRegion・passSpecOf・passSpecsOf・passPlan・mergePassPlans・targetScaleOf・targetDescriptorOf・resolvePassReads 約 120 行）。**型は Render に残す**（`Render.Pass`・`Render.PassPlan` の名前を守る）。pub は Render に 1 行の転送。新しいファイルの symlink（根・engine_full）と `layers cover`・`layers check`（役は `drawing`・規則が覆う見込み・例外を足さない）。共通の終わりを全部流す | 1.5 h |
| 2 | `Render.Internal.Modifiers` へ修飾（rounded〜scaled・turnedAll・rotatedAroundAll・anchorOf・outline 系・withParamsItem・snapped 系・tinted 系・masked・squashedY・boxAsPoly・blended・fade 系 約 450 行）、`Render.Internal.Inspect` へ描く物を調べる側（約 200 行）。**動かすだけ・腕は触らない**。コミットの題に「動かしただけ・腕は触らない」と移した def の一覧を残す（git log --follow が効かなくなるので・S9）。2 コミットに分けてよい。共通の終わりを全部（各コミットで） | 3 h |
| 3 | M17 を**手で**全腕にする（約 17 × 5 腕・Clipped の腕は第 10 節の表）。G3 は `expand-wildcard`（書き出せる）。`--apply` は test も書き換えるので、**`--apply` の後に `git checkout -- engine_world/test` で test を戻し、`refactor verify` を流し直す**（`--skip` は file:line だけで、test の 65 を外すのは現実的でない。src だけに絞る旗を道具へ足す案は、同じ旗を段 0 の門でも使うので、**足すなら段 0 でまとめて**＝推し）。Light.tintHalo は呼び手が Sprite しか渡さないので、Sprite の record を受ける形にして match を消す（S3・調べてから）。既にある飾りの `MultiMesh2d(_) => <_ と同じ>` は全腕に置き換える。bench は要らない（毎コマの道ではない）。N=37 | 3 h |
| 4 | **K2 の取り出し 3 つ**（`asShader`・`asScene3d`・`asMultiMesh2d`・`Render` に非 pub で網羅）を足し、K2 の子の中の 10 か所を Option を見る形へ。**K2 の子の外 7 と K1 の 8** を全腕にする（assetNames などは手・数の多い種類 Sprite・Box を先に並べる・S7）。毎コマの道（drawScenes3d・withoutShaders・drawShadersBy・glyphFingerprint）は bench で前後 3 回ずつ流して中央値で比べる（第 8 節）。取り出しを `@DontInline` にしない・`Some` の割り当てを見る。割り当てが目に見えるなら、その K2 は理由つきで「残す」へ。N=13（段 4 は +0.5 h） | 4.5 h |
| 5 | 残す 13 か所（S8・F4・drawScenes3d の外側）に理由の 1 行を足し、表（第 7 節）へ載せる | 0.5 h |
| 6 | `match-sites --check` を足す（第 7 節・人が決めてから） | 2 h |
| 計 | 段 0〜5 で **13〜14 h**・lint まで入れて **15〜16 h**（共通の終わりの `sync-engine-full`・reference-check を毎段入れた分を含む）。元の見積もり 6〜10 h より多い（分けを先にする・手で書く 28 か所・測る・毎段の配り直しのため） | |

## 6. Render.flix の分け方（役ごと）

| 子のモジュール | 入れる物 | 行数の目安 |
|---|---|---|
| `Render.Internal.Modifiers`（新規・名詞。Blender などの modifier と同じ数え方） | 修飾と *All 版（fade・tinted・rounded・outline・striped・checker・masked・squashedY・blended・boxAsPoly・snapped・turned・turnedAll・rotatedAroundAll・anchorOf・scaled・withParamsItem）と helper | 450〜550（腕を書いた後） |
| `Render.Internal.Inspect`（新規） | 描く物を調べる側（glyphFingerprint・assetNames・missingGlyphs・shaderSurfaces・surfaceZShared・withoutShaders・drawScenes3d・withoutScenes3d・multiMeshCountsOf） | 250〜300 |
| `Render.Internal.PassPlanning`（新規） | Pass の計画の def（段 1）。**`PassPlan` にしない**: 型 `Render.PassPlan` と同じ名前で、Render の中で `PassPlan.x` と書くと型と mod のどちらか読み違える。`Passes` は PostStack.Internal.Passes とかぶる | 130 |
| 既存 Extract・MultiMeshItem・PassReads・Silhouette・SpecFacts | 今のまま（K2 は取り出しを見る形へ） | 932（合計） |
| Render に残す | enum Item・PlacedItem・型（Pass・PassPlan・PassSpecRec・ShaderSurface・SoftSceneRec）・種類を作る def・**atCenter**・unwrapClip・leafOf・onLeaf・styleOf・toDrawables・非 pub の `asShader`・`asScene3d`・`asMultiMesh2d`・転送（pub の名前そのまま） | 600〜700 |

- ゲームから見える名前は **変えない**: pub は Render に残し、本体へ 1 行で転送する（前例: `Render.silhouette = Render.Internal.Silhouette.of`）。doc コメントは Render 側に残す。**新しい pub は足さない**（取り出しは非 pub）。
- 子は pub 必須（親から子を呼ぶのに pub が要る）。子の関数は pub でもゲームの src・test から呼ばない決まり（今の Internal と同じ）。
- **層（M1）**: 役は **`drawing`**（`layers.json` の rules で engine_world の頭 `Render`・`Light`・`Sorting` は drawing。docs/layers.md の表も同じ）。頭の規則が `Render/Internal/*.flix` も覆う見込みなので `layers add` は要らない。段 1 の終わりに `layers cover`・`layers check` で確かめ、**例外を足さない**。覆わなければ止めて相談。
- 新しいファイルごとに、根の `src/engine_world/Render/Internal/<名前>.flix` と `engine_full/src` の symlink が要る（前例 84bee35ad は根の入れ漏れの直し・engine_full 側は別）。`make sync-root-src-missing`・`make sync-engine-full` で張り、両方を git add する。
- 段 2 の後に Render.flix が 700 行を超えるなら、種類を作る def（約 260 行）を別の子へ分ける（今回はやらない）。

## 7. 網羅を守る lint（`match-sites --check`）

### 7.1 今ある道具
- `refactor match-sites <Enum> --catch-all`: 索引（flixlint --spans）から catch-all を数えられる。`--max N` は数の門。
- 凍結の前例: `layers freeze`（逆向き・IO・使われない pub などを数え、増えたら止め、減ったら縮める）・max-lines の exempt。
- コミット時の検査は `bin/lint-rules/precommit.json` の `checks`。layers は索引を中身のハッシュで新しいか決め、古ければ作り直してから検査する（0b7d1af12）。
- `forbid`（1 行の正規表現）は enum の型を知らず使えない。

### 7.2 形（S2: 新しいコマンドにしない）
`refactor match-sites <Enum> --check <json>`。索引を読む所・def の名前を引く所がもうあるので新しい `cmd_*.go` を作らず、既存の `go/cmd_refactor*.go` へ足す。
- 設定の JSON（例 `bin/lint-rules/enum-wildcard.json`）: 対象の enum の一覧と、enum ごとの許す表。
- 表のキーは **`Mod.def` だけ**（ファイルを含めると def を別のファイルへ動かしただけで止まる。Mod 名は一意）。値は理由 1 行。**理由の欄が空なら JSON の読み込みで常に止める**（差分の行で見るより簡単）。
- 1 つの def に catch-all が 2 つ（glyphFingerprint）なら数を持てる形にする。
- 動き: 表に無い所に新しい catch-all が出たら止める。表の項目が無くなっていたら「もう鳴らない・表から消す」と言う。**表に足して通す道にしない**: 足すのは S・F のように理由が型で言える物だけ。
- 対象は src のみ（test はパスで判定）。走らせる条件は engine 4 パッケージの src の .flix。コミット時は `layers` の後に流し、`layers` が作り直した索引を使い回す。
- 表は 13 行（S8＋F4＋drawScenes3d の外側）。K2 を取り出しへ寄せるので、K2 が残る分（bench で割り当てが見えて「残す」へ移した物）だけ増える。

### 7.3 直しとの関係・順序
lint は「増やさない」・直しは「減らす」。**推し: 直しを先・表つきの lint は後**（直した後なら表は 13 行で全部に理由が付く）。
ただし**数の門（S1）だけは段 0 で先に入れる**（数十分〜1 h）: 直している間に数が増えないことと、どこまで進んだかの目安が取れる。

### 7.4 ほかの enum へ広げる手間
設定の enum の一覧へ名前を 1 行足し、match-sites で数えた catch-all を表に載せる。ScreenPassKind（match 9・catch-all 7）・ScenePassSpec（13・1）・LightModel3d.LightKind（10・3＋内側 5）で、1 つ 0.5〜2 h。

## 8. 確かめ方（絵は変わらない）

この計画は挙動を変えない。確かめの口は第 5 節の「各段の共通の終わり」を使う。要点:
- **絵**: テンプレは engine を fpkg（`github:ababup1192/flix_game_engine`）越しに引く。engine を直した後に `make sync-engine-full` で配り直さないとテンプレの絵は前の engine のままで、SHA が変わらず「同じ」と誤読する。配り直してから `make reference-check`（各テンプレの `reference/SHA256SUMS.txt`）。補助に `make baseline-check SHOTS_CHECK=1 ONLY_2D=1`。前から落ちる場面は段 0 で控える。
- **ノイズ hash の担当と同時に配らない**（同じ置き場を書く）。段 0 で確かめ、混ざるなら順番にする。
- **速さ（S6）**: `make bench B=sprite_stress`・`B=scene3d` を、前後を **3 回ずつ流して中央値**で比べる。基準は `bench/sprite_stress/RESULTS.md` の見方に合わせる。**「残す」へ移す線は、段 0 で bench の揺れ（同じコードを 3 回流した幅）を測ってから決める**（3% が揺れより小さいかもしれない）。
- 毎コマの道で全腕にする時は数の多い種類（Sprite・Box）を先に並べる（S7）。
- 毎段 `match-sites Render.Item --max N` で数が計画どおり減ったか見る。

## 9. 守る決まり

- layers.json の例外を足して通さない。新しい子は役 `drawing` の頭の規則が覆う見込み。覆わなければ止めて相談。
- ゲームから見える Mod 名を変えない（pub は Render に残し転送・型は動かさない）。
- **新しい pub の口は足さない**。要る形になったら第 12 節（人に相談）。この計画の取り出しは非 pub で済む。
- lint は Go 側の追加（engine の拡張ではない）。作るかは人が決める（第 11 節）。

## 10. Clipped の腕（M4）— def ごと

一律に `bug!` にしない。`bug!` にしてよいのは「Clipped を剥がした値で当てる所」だけ。

| 場合 | def | Clipped の腕 |
|---|---|---|
| `onLeaf`（`onLeafIO`）の中・Clipped は届かない | fade・rounded・blended・snapped・tinted・masked・squashedY・boxAsPoly・turned・outline・outlineA・striped・checker・renameReads（scaled は既に `bug!`） | `bug!`（scaled と同じ文面）。tinted は onLeaf 経由か段 3 で確かめる |
| `leafOf(item)` で当てる | atCenter・anchorOf・rotatedAroundAll | `bug!` |
| `unwrapClip` の後で当てる | glyphFingerprint の中・assetNames・missingGlyphs・surfaceZShared・withoutShaders・withoutScenes3d・passReadNames・missingParamsWith・drawShadersBy の中・shaderSurfaces・multiMeshCountsOf（leafOf 後） | `bug!` |
| Clipped の再帰の腕を自分で持つ（onLeaf を通らない） | withParamsItem・snapItemAt・stripItem・mapItem・sceneIn・sceneInputsIn・scenesOfItem×2 | **今の再帰の腕のまま**。全腕にしても Clipped は再帰 |
| 剥がさない・ゲームが Clipped を渡しうる | Light.tintHalo（呼び手は Sprite だけだが型は Clipped も通す） | **素通し**（`=> item`）。`bug!` にすると挙動が変わる。S3 で Sprite の record を受ける形にできれば match ごと消える |
| 外側で Clipped を見る | drawScenes3d の外側（残す表へ）・Annotate.named3d（全腕・Clipped は今の腕） | Clipped は今の腕（named3d は `=> hit` で素通し） |

## 11. 危ないところ

- **Render.flix が上限ちょうど**: 腕を書く前に分けないと max-lines が落ちる。段の順を守る。
- **毎コマの道の速さ**: K2 を取り出しへ寄せれば腕が増えてメソッドが大きくなる心配はほぼ無くなる。代わりに `Some` を作る割り当てが増えうる → 段 4 で bench。Extract は pushPlaced が 8000 バイトを超えると JIT されない WhyNot があるので触らない。
- **expand-wildcard の限界**: 書き出せるのは 29。M の 17 は手。長い本体は複製が長くなる所を手で整える。`--skip` は行番号なので、段ごとに match-sites から作り直す。
- **配り直しの混線**: `sync-engine-full` の置き場をノイズ hash の担当と同時に書く恐れ。段 0 で確かめる。
- **別の担当が worktree でノイズ hash を直している**: Render.flix は触られていないが、マージで衝突しうる → 段 2 の頭で main を取り込む。
- テンプレート（game-starter など）は今索引が作れないが、この計画はテンプレのソースを触らないので影響しない（確かめには fpkg 越しの絵を使う）。

## 12. 人に相談（engine の拡張＝新しい pub が要る形）

この計画は新しい pub を足さない。次は**別の計画**として相談する:
- zMapped 3 か所・scenesOfItem 3 か所の重複の寄せ。同じ役の中だけなら新しい口は要らない（別の計画）。別の役をまたいで 1 つにするなら `Render` の新しい pub（例: z を写す 1 本）が要る → engine の拡張として相談。寄せ先を `Render.Internal` にすると L6 が増え layers が落ちる。
- 取り出し `asShader` などをゲームにも見せる（pub にする）かどうか。**推し: 見せない**（要る時に別に相談）。

## 13. 決めてほしいこと・任意の扱い

人の決め（12-06・推しどおり了承済み）のうち、レビューで変わった所:
1. 順序: 直し→lint。ただし数の門だけ段 0 で先（S1）。
2. lint を作る: **作る**。ただし `match-sites --check`・キーは `Mod.def`（S2）。見積もり 2 h（3〜4 h から下がる）。
3. 速さ: bench の揺れを段 0 で測ってから「残す」へ移す線を決める（3% は仮）。
4. 重複の寄せ: **この計画から外し、別の計画へ**（M6・第 12 節）。
5. scanItem: 聞かない。数えないと腕に WhyNot を 1 行（意図どおり）。
6. test 65 は残す・7. sound-novel は触らない・（変更なし）。
8. 子の名前: `Modifiers`・`Inspect`・`PassPlanning`（承認済みの Modify・PassPlan から S4 で変えた。理由は第 6 節。**軽い確認**: この 3 つでよいか。推し: よい）。

レビューの任意（S）の扱い:
- S1 入れる（段 0）。S2 入れる（第 7 節）。S4 入れる（第 6 節）。
- S3（tintHalo を Sprite の record へ）: **入れる**（段 3・match が消えて 7 腕が要らない。呼び手 2 つを確かめてから）。
- S5（G3 の置き場）: **入れる**。turnedAll・rotatedAroundAll・anchorOf は Modifiers・atCenter は Render に残す（第 6 節）。
- S6（bench は 3 回ずつ中央値）: **入れる**（第 8 節）。
- S7（数の多い種類を先に並べる）: **入れる**（段 4・手間が無く遅くなる心配が減る）。
- S8（F の pushClipped の書き方）: **入れる**。pushClipped は網羅済み（第 3.2 節）。F は 4 に直した。
- S9（段 2 は動かすだけ）: **入れる**（コミットの題に移した def の一覧）。
