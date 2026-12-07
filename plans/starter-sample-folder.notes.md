# starter-sample-folder 引き継ぎメモ

## 段 1 の終わり（調べ）
- refactor の索引（build/refactor/spans-resolved.decl.tsv）が無く `--cached` が使えなかったので、テンプレートの .flix は Read/cat で全文を読んだ（src 15 本 1,215 行の全部が小さい。grep は .md・JSON・Go だけ）。
- 引く向きは starter-trim §1 の表のとおりで、さらに次が分かった（表に無かった物）。
  - 骨組みから見本への参照は 9 ファイル 約 25 か所: World（Screen.Play の payload・initial・step・heroBox・placeHero・heroAt）・Res（Docs・Res・build・withSample・withKeys）・Controls（inputOf・step・loadDocs・reload*・docTable）・View（In.hero/heroBox・halo・hero・quitPrompt の出所）・Starts（at）・E2e（x・y の問い・指紋）・Shots（initialWorld は World.initial だけで済む）・DocSchemas・project.json（editor.resources の sample・keys）。
  - 骨組みの機能が見本の Doc に同居している: `SampleDoc.quitPrompt`（終了の確認の文言）。`World.Quit`・`Press`・`askQuit` は主人公でなく骨組み。
  - 型の向き: World → Res（Res は World を使わない。lint の module-cycle はファイル単位で型の参照も数える）。見本が World を引くと輪になる。見本の `starts`・probe は World でなく**見本の状態**を受ける形にしないと輪になる。
  - flow は `e2e/*.flow` だけを引く（go/internal/flow/run.go:70・サブフォルダは引かない）。walk.flow が見本の問い（x・y）を使うので、見本を消して walk.flow が残ると flow check が落ちる。
  - Flix の record の欄は条件で消せない。見本の型が出てくる所は、1 か所に束ねない限り「骨組みの各所の編集」になる。
- 骨組み＋部品の計画（engine-skeleton-recipes.md）は game-starter-3d の話で、game-starter 2D には触れない（§5.1 で 2D は残す）。部品の口（step・docFiles・reloadRows・probes・drives）の形は本計画の「差し込み口」とほぼ同型。→ 衝突でなく、同じ口の設計を共有できるかが論点。

## 段 2 の終わり（計画を書いた）
- 計画: plans/starter-sample-folder.md（第 1 版）。おすすめは「型の別名 4 本（Slot）＋口の record（Part）」・普通のフォルダ・quitPrompt は View の定数へ。
- 片付けは 3 手（rm＋assets・Slot の 5 行・project.json の 2 欄）。2 手にするには project.json の合成が要り engine 拡張＝相談事項。
- 未確認（スパイクで確かめる）: 効果つきの関数を record の欄にする・`@Test` を src/sample に置けるか・trait＋連想型。
- 次の担当（レビュー）は §3.1 の Flix の形と §2 の依存の表（私が目で読んだだけで機械では確かめていない）を見てほしい。

## レビュー 2 回目（第 3 版・76 点・必須 5）
- 本文は plans/starter-sample-folder.review2.md。1 回目の必須は ○ 4（2'・2・5・6）・△ 3（1・3・4）。
- 新しい必須: A 目印の数と一覧の行数の一覧が §1 と §3-6 で別物 / B SampleView の引数に atlas・アトラスの名前・倍率・t・色が無い（Res.atlasName・World.spriteScale を呼ぶと葉でなくなるが lint では止まらない）/ C TestDocs の checkFiles（ThemeDoc も照らす）は骨組みに残す / D quitPrompt を移すと SampleDoc に死んだ欄が残る / E 試しの終わりを「check 緑」でそろえる。
- 葉の形は module-cycle・rule-to-view・view-no-world に当たらないことを lint/rules.flix で確かめた。jargon に「見本」は無い（「印」単独は warn）。
- 索引が無いので .flix は Read で全文。grep は .md・JSON・Go・Makefile だけ。

## 第 3 版の直し（レビュー 2 回目 76 点を受けて・親）
- 必須 A〜E を本文へ: 合格線 2 を「usages の表の所が目印か一覧のどちらかに載る」へ・SampleView の引数を全部書いた（atlas・名前・倍率・t・色 2 つ）・テストを名前で仕分け・SampleDoc の quitPrompt の欄は消す・試しは 4 本で終わりを 3 つにそろえる。
- 推奨: 目印の書き方（1 行 1 つ・半角コロン・消す→未使用の向き）・src/sample も段 1 で確かめる・見積もり全体 3 時間。レビュー役の見込みは直せば 85 点越えで、3 回目は要らない。

## 段 1 の確かめ（2026-12-05・sonnet）
場所: `make new-game-check`（NAME=newgamecheck TITLE=check・W/H 既定）で産んだ build/new-game-check。`make new-game-check` は 1 分 30 秒で緑（check・test・lint-flixlint・render-all）。

### レビュー §1 の表と refactor usages の照らし（機械で確かめた）
表のとおりで、ずれは次の小さな物だけ（段 2 で見落としやすい所）。
- **TestStarts も `World.heroAt` を引く**（TestStarts.flix:5 `heroOf`）。計画は「TestStarts は丸ごと見本へ」なので移すだけで済む。
- **TestRules の `testHeroClampedInsideScreen` が `World.heroAt`・`World.heroBox`、`testHeroBoxFollowsTheSprite` が `World.spriteScale` を引く**（どちらも見本へ移す側）。`heroX`（TestRules.flix:15）は `World.heroAt` の薄い包み。残す 5 本（quit 3・tapAt 2・layers 1）が `heroX`・`w0`・`res()` を使うかは段 2 で確かめる。
- **TestRules.d（TestRules.flix:7）が `SampleDoc.Doc` を型で書く**。`res()`（9〜11 行）が `Docs` の sample・keys を組む。ここが TestRules に残る参照。
- **`World.moveHero`**: 呼び手は `World.step` の 1 か所だけ。`World.placeHero`: 呼び手は `Starts.at` 1 か所だけ（表どおり）。`World.heroBox` は World 内（placeHero・moveHero）・View.inputOf・テスト 2 本。
- `World.initial` を引くのは Game・Shots・TestGame・TestRules.w0（見本の物ではない。Shots は `World.initial` だけで済む）。
- `Res.atlasName` を引くのは Res.atlases・Res.bakedOf・View.heroSpriteAt・TestGame（TestGame は骨組みに残る）。`World.spriteScale` は View.heroSpriteAt・World.heroBox・TestRules。**SampleView の引数（atlas 名・倍率）の必須 B の指摘どおり**。
- `quitPrompt` の欄: `SampleDoc.Rec#quitPrompt`（SampleDoc.defaultRec 組み立て・SampleDoc.spec 読み・書き・View.inputOf 読み）と `View.In#quitPrompt`（View.inputOf 組み立て・View.quitPrompt 読み）。**`View.quitPrompt` は関数名でもある**（View.layers から 1 回呼ぶだけ）ので、計画の「`quitPrompt` を View の定数へ」は欄 `In#quitPrompt` と関数 `View.quitPrompt` の名前がぶつかる。定数に別の名前を付けるか `In#quitPrompt` を消して定数を直接読むかを段 2 で決める。
- `Res.Docs#sample`/`#keys`: Controls.loadDocs（組み立て）・Res.build（読み）・TestRules.res（組み立て）。`Res.Res#sample`: Res.build・Res.withSample・View.inputOf・World.moveHero。`Res.Res#keys`: Res.build・Res.withKeys・Controls.step。
- `Res.withSample`・`Res.withKeys` の呼び手は `Controls.reloadSample`・`reloadKeys` だけで、どちらも `Controls.docTable` から名前で渡される。
- Controls: `Controls.inputOf` は `Controls.step` だけが呼び、型に `World.Input` を使う。`World.Input` は Controls.inputOf・World.moveHero・World.step が型で引く（Controls.inputOf を消すと World.Input は World の中だけの参照になる。pub のまま）。
- Starts: `Starts.coordOf` は `Starts.at` だけ。`Starts.at` は `Starts.all` から名前で渡される。E2e: `E2e.heroCoord` は table の x・y の 2 本、`fingerprint` が `World.heroAt` を引く。
- DocSchemas.files は DocSchemas.write と TestDocs.testShippedDocsMatchTheirSpec が引く（SampleDoc.spec・SampleDoc.rec・SampleDoc.defaults の 1 行と ThemeDoc の 1 行。**KeysDoc は files に入っていない**ので、keys.schema.json の検査は今も無い）。
- 索引が `SampleDoc`・`KeysDoc` を単独で引けない（`SampleDoc.Doc`・`SampleDoc.rec` のように def・enum で引く）。`SampleDoc.Doc` の型の注記は Res（Docs・Res・withSample）と TestRules.d、`KeysDoc.Doc` は Controls.inputOf と Res（Docs・Res・withKeys）。
- 骨組みの .flix は Shots・Game・Main・render/SceneRender に見本への参照は無い（grep で sample・hero の字も 0）。
- JSON・md 側: project.json の editor.resources は `sample`（57〜62 行）と `keys`（63〜68 行）の 2 つ。README は 3 行目・31 行目（主人公）と 51 行目（sample.kind.json）。e2e/vocab.json の x・y・at の doc 文。sprite.json の `hero`。

### src/sample と test/sample（空に近い小さな mod を置いて試した。試したら消した）
- flix check: src/sample の下の mod も test/sample の下の @Test も拾う（src/render と同じ。flix.toml に列挙は無い）。`bin/fge test`: test/sample の @Test が流れた（19 → 20 本）。
- refactor の索引: search・usages が src/sample と test/sample の名前を引ける（索引の後に置いたファイルも「字」で拾う）。
- lint-flixlint（lint/rules.flix）: `src/sample/ProbeView.flix`（src/*View.flix の判定が `src/` の下のどこでも効く）は View の層に数わった — World.World を受ける def に **view-no-world** が出た。`src/sample/Probe.flix` は規則の側に数わった — View.frame を呼ぶ def に **rule-to-view** が出た。World が Probe を呼び Probe が World・View を呼ぶ輪に **module-cycle** が出た（ファイル単位・src/sample も数える）。pub-no-caller も働く（テストからも呼ばれない pub は警告。`Probe.viewUp`・`peek` が引っかかった）。空に近いだけの置き方では緑。
- prebuild: project.json の prebuild は deps を**ファイルの名前で列挙**（assets の theme・sprite と src/Palette.flix・src/ThemeDoc.flix だけ）。src/sample も test/sample も deps に入っていないので、動かしても出もしないし邪魔もしない。
- e2e の flow は `bin/fge flow check`（引数なし）が `e2e/*.flow` だけを引く。`e2e/sub/bad.flow` を置いても引数なしの check は緑のまま（明示のパスで流せば読む）。なので walk.flow は e2e 直下に置く（quit.flow も）。

### flow
- `bin/fge flow check`: ok（9 手）。`bin/fge flow run e2e/walk.flow`: ok（62 フレーム・指紋 `52f658c4`・最後の `hero=120.0000012000001,60.0|quit=Playing`）。jar 作りを入れて 13 秒。
- 注意: `flow check` が「vocab.json が src/World.flix より古い」と出す。flow run が vocab.json を書き直した（段 2 で probes を触ったら `make flow-vocab`）。
- 見本を外す段 2 の後の比べ用: walk.flow の指紋 `52f658c4` は主人公の分を含む。walk.flow を主人公だけにして quit.flow を分けたら、指紋は変わるので比べに使わない。

### 直す前の PNG（段 2 の byte 比べ用）
- 場所: `/private/tmp/claude-501/s/587416413542/scratchpad/sample-before/`（main.png・quit.png の 2 枚と SHA256）。
- main.png `66f7f7be…c4c9c47`・quit.png `990efa25…fa41d`（全文は SHA256 ファイル）。同じ木で `bin/fge render --all` をもう 1 回流して 2 枚とも byte 一致を確かめた（描き出しは決まった絵）。
- project.json の shots は `["main", "quit"]` の 2 つ。比べる時は同じ `make new-game GAME=… NAME=newgamecheck TITLE=check`（W/H 既定）で産む。

### 段 2 への申し送り
1. 上の表のとおり参照は計画どおり。**quitPrompt の名前のぶつかり**（欄 `In#quitPrompt` と関数 `View.quitPrompt`）と、TestRules の残す 5 本が `heroX`・`w0` を使うかだけ先に決める。
2. Controls.inputOf を消すと `World.Input` の使い手は World の中（moveHero・step）だけになる。見本の Sample.step に移すなら `Input` は Sample 側（引数で軸を受ける）へ。
3. lint の 4 規則は src/sample を拾って働く。SampleView.flix は View の層（World を受けない・引数で受ける）、Sample.flix は規則の側（View・World を引かない）。pub-no-caller は、移した pub がテスト・骨組みから呼ばれていれば出ない。
4. KeysDoc は DocSchemas.files に無いので、移しても spec の検査は変わらない。
5. 直しの周は `bin/fge check`（約 3 秒）で回し、最後に `make new-game-check`（1 分 30 秒）。

## 段 2 の実装（2026-12-05・sonnet）
枝 worktree-agent-a151f4c777286af51・コミット 6ad0dff86（main を先に merge した。worktree の土台が古く、AGENTS.local.md の「見本の部分」の節が無かったため）。
- 新規: src/sample/Sample.flix（init・heroBox・place・step・axisOf・Board・Axis）・SampleView.flix（halo・hero。色 2 つ・atlas・名前・倍率・t は引数）・test/sample/TestSampleDocs・TestSampleRules・e2e/quit.flow。移動: SampleDoc・KeysDoc・TestStarts。修正: World・View・Controls・Res・Starts・E2e・DocSchemas・TestDocs・TestRules・walk.flow・SampleDoc の欄・sample.kind.json・schema・README・AGENTS.local.md・scaffold.go。
- 決めた事: `In#quitPrompt` の欄を消し View の非 pub の `quitPromptText()`。`Controls.inputOf` は `Sample.axisOf` へ移し、`World.Input` は `Sample.Axis` の別名で残し目印。TestRules.res・w0 は pub にして TestSampleRules が使う。
- 合格線 2: `grep -rn '見本:' src test` は 35 行（Res 6・World 7・View 9・Controls 5・E2e 3・Starts 2・DocSchemas 1・TestDocs 1・TestRules 1）。目印を書けない所の一覧は AGENTS.local.md の 3 に 5 行（project.json の 2 つ・vocab.json・README 3 か所・sprite.json hero・doc-schema）。
- 合格線 3: new-game-check の build/shots の main.png・quit.png は直す前と SHA256 が byte 一致。
- Sample.flix・SampleView.flix の `Res.`・`World.`・`View.` の字は 0、`use` は `fge::` だけ。
- 門: new-game-check 緑・flow check/run（quit 3 フレーム・walk 30 フレーム。walk の指紋は 52f658c4 のまま）・go test scaffold ok・jargon ok・check-docs-sync ok。

## 段 3 の試し（2026-12-05・sonnet の担当を `claude -p` で 4 本）
置き場: scratchpad の trial/<old1|old2|new1|new2>（ストリームは <名前>.stream.jsonl）。前の形は 331803cbe の worktree から `make new-game`、新しい形は main（db7dbfc7f）から。依頼文は 4 本とも同じ。`--model sonnet --disallowedTools Agent Task --permission-mode acceptEdits --allowedTools Bash Read Edit Write Glob Grep`。新旧どちらにも AGENTS.local.md に「見本の部分」の節があった。

| 本 | 手数（tool_use） | 費用 | 時間 | check（自分で流した） |
|---|---|---|---|---|
| old1 | 19（Bash 17・Read 2） | $0.651 | 153 秒 | 緑 |
| old2 | 24（Bash 22・Read 2） | $0.727 | 227 秒 | 緑 |
| new1 | 11（Bash 11） | $0.347 | 96 秒 | 緑 |
| new2 | 12（Bash 12） | $0.400 | 109 秒 | 緑 |

- 平均: 旧 21.5 手・$0.689・190 秒 / 新 11.5 手・$0.374・103 秒。新は旧の **53.5%**（半分は 10.75 手）。
- **合格線 1: わずかに未達**（手数の比 0.535）。費用は 54%・時間は 54%。4 本の合計は $2.13（上限の $2 を $0.13 超えた。new2 を流す前の見込みが $2.08 で、止めるか迷ったが 4 本目まで流した）。
- 新の 2 本は作業管理の呼び出しも Read・Edit も使わず、Bash（python3・rm・grep）だけで直した。
- 担当が迷った所（新）:
  1. `rm -r` が確認待ちで止まり、何も消えていなかった（`rm -rf` で 1 手やり直し。2 本とも）。AGENTS.local.md の手順が `rm` だけなので、`-f` を書くか確認なしで消す形を示す。
  2. 消した後は `bin/fge refactor`（索引）が組めず、`grep` を打った時に PreToolUse の hook が refactor の答えを返して回り道（new1 で 2 回・new2 で 1 回）。見本を消す時は grep の置き換え先がまだ無いので、手順に「消す前に目印の `grep -rn '見本:'` を打つ」を足すと 1〜2 手減らせる。
  3. `TextDraw.centeredAt` が 1 要素を返すのでリストに包む型エラーが new2 で 1 周、BSD の `sed -i` が使えず python へ切り替えが new1 で 1 周。View の「はじめよう」の書き方の例が節に無い。
- 旧の 2 本は 19〜24 手で、主な差は Starts・World・Res・Controls の使う側を 1 つずつ探して直す周回。
- 費用の見積もり（$1.3）は低かった。1 本 $0.35〜0.73。

## 段 3 の追い試し（2026-12-05・手順を直した後の 1 本）
main eb58cfb80（外し方を「目印を先に一覧 → rm -rf → 直す」に直した後）から new3 を 1 本。依頼文・設定は前の 4 本と同じ。
- new3: **13 手**（Bash 13）・$0.475・108 秒。check は親が自分で流して緑。
- 直した 2 点は効いた: 1 手目に `grep -rn '見本:'` を打ち、`rm -rf` は 1 回で通った。hook の回り道も 0。
- 代わりに、骨組みの .flix を `cat` で 4 回読み直した（World・Controls・Starts・DocSchemas を 3 回）。出力が長く切れたのを読み直したと見る。直しは python の置き換えをまとめて 3 回と check 2 回。
- 新 3 本の平均は 12.0 手で、旧 21.5 手の 56%。合格線（半分以下）には届かない。ばらつき（11〜13 手）の中で、手順の直しは手数に出ていない。

## 段 3 の追い試し 2（2026-12-05・節に「前後つき grep」と字の葉の例を足した後）
- new4: 14 手（Bash 12・Read 2）・$0.405・93 秒・check 緑。new5: 11 手（Bash 10・Read 1）・$0.370・118 秒・check 緑。
- 型エラー（`expected 'List[PlacedItem]', found 'PlacedItem'`）は 2 本とも 0（前の 5 本は全部 1 周していた）。例は効いた。
- 残る回り道は PreToolUse の hook: .flix への `sed -n`・`grep` が止められ、refactor の答えを返されて打ち直す（new4 で 2 手・new5 で 2〜3 手）。
- 新 5 本（11・12・13・14・11）の平均 12.2 手＝旧 21.5 手の 57%。手数は 11 前後が底で、合格線（10.75）は hook の回り道を消せば届く見込み。
