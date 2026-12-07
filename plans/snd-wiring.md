# snd-wiring: 音の配線（登録・名前の型）を道具に任せる案（第 2 版）

状態: 案（読むだけの担当が作成・レビュー 1 = 72 点を受けて直した）。前の版は scratchpad の snd-wiring.v1.md。
実装は別担当。go の道具の変更は人への相談が先。engine・engine_world の pub 追加は要らない（Sfx・Loop・collect は既存）。

## 0. 事実（根拠は notes）
- `swap` は存在しない。`bin/fge` の口にも go にも無い。文言の元は bin/lint-rules/hooks.json:90（assetGuard.message）・go/internal/snd/spec.go:106・go/internal/px/spec.go:280 の 3 か所だけ。
- asset-guard は `cp atelier/… assets/…` を止める。AI が assets/ へ写す道は無い。
- C1・C2 が通った道は sounds の path を `atelier/sfx/x.wav` のままにすること。runtime（ProjectLoader は根からの相対）も web 書き出し（checkAssetPath は在否だけ・Opus 化も sounds の path から組む）も通る。
- snd build は WAV を書くだけで、project.json は触らない。
- **Studio の採用の動きは未確認**。Studio のソースはこのリポジトリに無い（go/internal/dashboard・proposal の picks は別の仕組み）。別リポジトリも手元に見つからなかった。
  手がかりは docs/glossary.md の「アトリエ」節だけ: スロット = 「assets/ のパス = 差し替え点。スロットは動かず、中身が替わる」・採用（promote）= 「候補の中身をアセットスロットへ移す。候補ファイル削除」・前の中身は `atelier/archive/` へ積む。
  これを素直に読むと、採用は **path を書き換えず assets/ の同じ茎へ中身を写し、atelier/ の候補を消す**。その場合、atelier/ を指した sounds は採用の後に WAV が無くなって鳴らない（web 書き出しは checkAssetPath で失敗）。推測であり、確かめる手は人への質問（§5-1）。

## 1. 案の核
単一の元 = project.json の `sounds`（runtime が読む）。snd build がそこへ書き、そこから Flix の名前の型を作る。

### 1-1 登録（snd build が済ませる）— 書く path は §5-1 で決まる
- name = target の茎、looping = (loop_start_ms がある or kind=bgm)。kind=ui・sfx は一発側（looping=false）。
- path の既定案（推し・A）: target をそのまま（atelier/…）。C1・C2 で実績があり、AI だけで完結する。
  B: `assets/sfx/<茎>.wav` を書く（Studio の採用 = スロットへ写す、の読みに合う）。ただし採用までは WAV が無く、鳴らす・web 書き出しが通らない。A と B は人が決める（§5-1）。
- 同名の扱い:
  - 同じ name・同じ path → 何もしない。
  - 同じ name・別の path で、既存が assets/ の採用済み（ファイルがある）→ 触らず 1 行知らせる。
  - **同じ name・別の path で、どちらも atelier/（別の star が同じ茎へ書く: atelier/sfx/hit.wav と atelier/ui/hit.wav）→ 失敗して止め、直し方（茎を替える）を出す**（黙って落とさない）。同じ star の 2 回目の build は「同じ path」なので止まらない。
- 書き方: 全体を整形し直さない。`"sounds"` の値の範囲を、文字列の中の `]`・`"// sounds"` のような鍵・複数行の配列を数える走査で決め、その範囲だけ差し替える（周りに合わせて 1 行 1 物か複数行か）。
  **書いた後に全体を読み直し、sounds 以外の鍵と値が前と同じか確かめる。違えば書かずに「この行を足す」を出す**（失敗を既定の検査にする）。`--check` では書かない・`--no-register` で止められる。
- SoundNames.flix が無いゲームで登録したら「`bin/fge snd sync` で名前の型を作れる」を 1 行出す。
- schema の label を直す（Studio のフォームに出る）: templates/*/project.schema.json の sounds.path「音ファイルの場所（assets/ からの相対）」→「音ファイルの場所（ゲームの根からの相対。atelier/ のままでも鳴る）」（A の場合。B なら今の字を「assets/」のまま）。テンプレは game-starter・game-starter-3d だけ。

### 1-2 名前の型の生成（opt-in・名前は固定）
- 置き場: `src/SoundNames.flix`（Mod `SoundNames`）。ファイルを置かないゲームは何も変わらない。`"soundNames"` の設定欄は作らない（YAGNI）。
  retro3d-horror-starter の手書き `Sounds`・C1 の `Sound`・C2 の `Audio` と別名。描き出しの `Shots` とも別名。
- 型の名前: **`Shot`・`shots` は使わない**（描き出しの shot = `Shots.names`・project.json の `"shots"`・`make render SHOT=` と取り違える）。
  一発の音の enum は `SfxName`、鳴り続ける音の enum は `LoopName`（engine の `Sfx[s]`・`Loop[s]` と同じ字で、型名にはならないので衝突しない）。
  生成するのは **enum と名前の関数だけ**:
  `pub enum SfxName`・`pub def sfxNameOf(s: SfxName): String`・`pub enum LoopName`・`pub def loopNameOf(l: LoopName): String`。
  **包み（shots/songs）は作らない**。ゲーム側（starter の 1 行が写経元）:
  `App.withAudio(ws -> Sfx.collect(SoundNames.sfxNameOf, () -> events(ws)))`・`Sfx.play(SoundNames.SfxName.Confirm)`。
  → 生成する Flix が減り、§5 の旧 1（包みの試し）が要らない。
- case 名 = 茎の PascalCase（`step_0` → `Step0`）。数字始まり・予約語・**変換後の衝突（`step_0` と `step0` がどちらも `Step0`）**は snd build / snd sync が止めて直し方を出す。
- 空の側（一発 0 個・鳴り続ける 0 個）は enum も関数も出さない（空の enum・空の match に頼らない）。
- 生成物の先頭に 1 行「bin/fge snd sync が書く・手で直さない」。git に入れるのは必須（無いと clone 直後にコンパイルが通らない）。
- lint との整合（生成物を手で直させない）:
  - pub-no-caller（game-starter/lint/rules.flix・「外の mod から呼ばれない pub」）: 鳴らしていない BGM の `loopNameOf` が当たると、AI が生成物を手で直す。
    (a) 空の側を出さない（上）に加え、(b) pub-no-caller が「先頭の 1 行がある生成物は見ない」を足す。(b) は門を弱めるかに当たるので人へ（§5-3）。(b) を断られたら (a) だけで行き、使っていない音が残るゲームでは allowIn を使う。verb-names は当たらない。
  - `bin/fge audio` の「論理名の字がコードに無い」警告: 生成物に全部の字が入るので常に黙り、使っていない音を見つける合図を失う。
    → audio は生成物（先頭の 1 行を持つファイル）を字の検索から外し、代わりに「SoundNames の case がゲームのどこかで使われているか」を警告にする。
  - 古さの検査も audio に足す: 生成物の case 集合と sounds が合うか。ずれたら「bin/fge snd sync」と出す。生成物の先頭の 1 行がある時だけ見る（retro3d の手書き `Sounds` には触らない）。重さ（problem か warning か）は §5-3。
- `bin/fge snd sync`: 録音・外の素材を sounds に足した時に型だけ作り直す（登録はしない）。

## 2. 文言の直し（①）は ② が入る前でも嘘にならない字にする
対象（場所は bin/lint-rules/hooks.json。agents-pack/bin/ は無い）:
- hooks.json:90 assetGuard.message・go/internal/snd/spec.go:106・go/internal/px/spec.go:280 の 3 か所を、次の事実だけにする（登録の自動化に触れない）:
  「AI が作る素材は atelier/ に書く。atelier/ の WAV は project.json の sounds の path にそのまま書けば鳴る（今は path を手で書く）。assets/ へ写す採用は人が Studio で行う。`bin/fge swap` は無い」。
  ② が入った時に 1 語足す（「snd build が登録する」）。px 側は絵のスロット向けに「sprite を atelier/ のまま使う手順」が成り立つか確かめてから（未確認なら swap の字だけ消す）。
- docs/audio.md「最短手順」: 合成した音の手順を「snd build → sounds に載せる → 鳴らす」に直す（①の時点では path を手で書く）。② が入ったら「載せる」を自動に。録音素材は assets/ に置いて手で sounds へ。
- guide time-audio: 「作る→置く→登録→鳴らす」の 1 節を足す（①の時点では登録は手）。配る AGENTS.core.md には足さない。
- 台本の例（art/sfx.snd.star・bgm.snd.star）の写経元をテンプレ（game-starter・game-starter-3d）に置く（④）。写経元がゲーム側に無いことが S2 の 3 呼び（rpg-starter を見に行った）の原因。
- docs/snd-ops.md は生成物なので触らない。

## 3. 既存ゲームへの影響
- sounds 済みのゲームは同名・同 path で何もしない。SoundNames.flix の無いゲームは生成なし。Mod 名の変更なし・layers.json の例外なし・engine の pub 追加なし。
- sounds の無いゲームだけ新しく sounds が足される（C1・C2 が手でやったのと同じ）。
- 触る所: go/internal/snd（run.go cmdBuild と新しい登録・生成）・go/audio.go・templates/game-starter/lint/rules.flix（(b) を人が許した時だけ。game-starter 2D と 3D の 2 つ）・bin/lint-rules/hooks.json・テンプレ 2 つ・docs。

## 4. 測り
各段を分けて測り、効いた段だけ入れる。
1. **基準**: 同じお題・同じ S1 終わりの写し（~/Desktop/engine-bench/spike/s1end-b）から、**今の main をそのまま**S2 まで回した物（RPG・PF 各 2 本）。C1・C2・engine-bench-s2 の数字は版も hook の文言も違うので参考にとどめる。
2. **① だけを入れた版**（文言・docs・guide・schema の label・テンプレの写経元は無し）を同じ回数回す。①の効き目（採用の迷い 6〜9 呼びが消えるか）をここで見て、②（登録）③（型の生成）の要否を決める。
3. ① で足りなければ ②、さらに ③・④（テンプレの台本）を 1 段ずつ足して回す。
数える（python3 -I で jsonl から。S1 と S2 を別に）:
- (1) 音のために engine（~/Desktop/flix_game_engine 側）の docs・go・templates を見に行った呼び（audio.md・snd-ops.md・rpg-starter の star への cat・grep・sed）。ゲームの側の口（`bin/fge guide time-audio`・`bin/fge api`）は数えない。
- (2) 採用で迷った呼び（`swap`・`--list`・`atelier/archive`・`promote` への grep・cp の止められ・`--help`）。
- (3) 音の配線の手: sounds を手で書いた・enum と名前の写像を手で書いた・audio の問題を直した呼び。
- 補助: 初回の snd build が通るまでの回数・`bin/fge audio` の問題数・生成物を手で直した回数（0 であるべき）。
合否（外れに強い形）: 本ごとの値を全部並べ、各本が基準の最良の本以下に収まるかを見る。
(1) 2 本とも ≤ 3 かつ平均 ≤ 2・(2) 2 本とも 0（①の版から）・(3) ③ の版で手書き 0。音の質（snd build の gate）・check・flow は落とさない。全体の応答数は参考（音以外のぶれが大きい）。

## 5. 人へ聞く点（推しつき）
1. **登録する path（Studio の採用の動き）**: Studio の採用は path を書き換えるのか、assets/ の同じ茎へ写して atelier/ の候補を消すのか（glossary は後者に読める・ソースは未確認）。
   - 推し A: atelier/ のまま登録する。AI だけで完結し C1・C2 で実績あり。ただし後者なら人が採用すると音が消えるので、Studio 側を「atelier/ を指す sounds は path を assets/ へ書き換える」に合わせる必要がある（Studio 側の変更・このリポジトリの外）。
   - B: assets/<茎> を書く。Studio の動きに合うが、採用まで鳴らず web 書き出しも通らない。
   - 先に Studio の持ち主へ動きを確かめる（これで決まる）。
2. **生成物の名前**: `SoundNames`・`SfxName`・`LoopName`・`sfxNameOf`・`loopNameOf`（描き出しの shot と別。包みは作らない）で良いか。代わりの候補: `Effect`・`Music`。推しは上。
3. **生成物の古さと pub-no-caller**: 古さを problem（止める）にするか warning か（推し: problem。ずれても型は通るので warning は気づかれない）。
   pub-no-caller に「生成物の先頭 1 行を持つファイルは見ない」を足してよいか（門を弱めるかの判断。推し: 足さない・空の側を出さない (a) だけで行き、残る 1 件は allowIn）。

## 人の決め（2026-12-07）
- 登録する path は A（atelier/ のまま）。名前と古さ・pub-no-caller は推しどおり。① の文言の直しは次の S1 に入れる。
