# snd-wiring レビュー 1（読むだけ・java/go/make は回していない）

点数: **72 / 100**

事実の段（swap が無い・atelier/ の path で runtime と web 書き出しが通る・snd build は WAV だけ）は確かめた範囲で正しい。
方向（単一の元 = project.json の sounds・道具が登録まで）も筋が良い。減点は「採用の流れとの整合が未確認」「生成物の名前と lint」「測りの比べる相手」の 3 つ。

## 確かめたこと（根拠）
- `Sfx.collect(nameOf: s -> String, f: Unit -> Unit \ ef): List[String] \ (ef - Sfx[s])`・`Loop.collect(...): List[App.Sustain] \ (ef - Loop[s])`（src/engine_world/Sfx.flix:29・Loop.flix:29）。
  `App.withAudio(sfx: {before, after} -> List[String] \ ef, app: App[w, ef])`・`App.withSustained(f: w -> List[Sustain] \ ef, ...)`。型は案と合う。
- 試しの型は engine_world/test/TestSfxLoop.flix（Shot・Hum を enum で持ち collect を直に呼ぶ）。**collect を包む関数の試しは無い**。
- exportweb_bundle.go checkAssetPath は在否だけ・exportweb_compress.go の Opus 化は sounds の path から組む → atelier/ のままでも圧縮まで通る。
- 文言「採用は swap」は bin/lint-rules/hooks.json:90・go/internal/snd/spec.go:106・go/internal/px/spec.go:280 の 3 か所だけ（docs・skills には無い）。
- game-starter の lint/rules.flix の pub-no-caller は「src/ の pub で、外の mod から呼ばれない物」を止める。allowIn は名前ごと。
- go/audio.go checkAudioGame は「論理名 = 茎」「path の在否」「再生呼び出しの字が sounds にある」「論理名の字がコードのどこかにある（警告）」。
- templates/game-starter/src/dev/Shots.flix（`Shots.names`）と project.json の `"shots"` は**描き出しの場面**の名前。
- templates/*/project.schema.json の sounds.path の label は「音ファイルの場所（assets/ からの相対）」。

## 直すべき点（重い順）

### 1. 登録が「採用は人」の決まりとぶつかる・Studio の採用の動きが未確認（観点 1）
- agents-pack/guide/check.md:24 は「assets/ へ写して採用するのは人の判断」。hook の文言と glossary の作りは
  「project.json は assets/ のスロットを指し、Studio が候補（atelier/）をスロットへ入れ、前の中身を atelier/archive/ へ積む」形に読める。
  案の「採用すると path が書き換わる」は Studio（このリポジトリに無い）の動きの推測で、根拠が notes に無い。
  もし Studio が path を書き換えずスロットへ写すだけ、あるいは候補を archive へ動かすなら、atelier/ を指した sounds は採用の後に鳴らない・古い方を鳴らす。
- 決めること（人へ）: (a) atelier/ を指したまま出荷してよいか（今の check.md は禁じてはいないが「採用」の意味が空になる）、
  (b) Studio の採用が path を書き換えるのか、assets/ の同じ茎へ写すのか。(b) が後者なら、登録は `assets/sfx/<茎>.wav` を書き、
  まだ無い間は atelier/ を指す…のような 2 段は要らず、むしろ「atelier/ を指す」を正とし Studio の側を合わせる、のどちらかを先に決める。
- 同名の扱い: 「同名があれば触らない」は人の採用を守るには正しいが、**別の star が同じ茎へ書く**（atelier/sfx/hit.wav と atelier/ui/hit.wav）を黙って落とす。
  path も違い、どちらも atelier/ の時は止めて直し方を出す（知らせ 1 行ではなく失敗）。
- 部分差し替え: 「"sounds": [...] の字だけ差し替える」は、字列の中の `]`・`// sounds` の鍵・複数行の配列を考えた走査が要る。
  書いた後に全体を読み直して「sounds 以外の鍵と値が前と同じ」を確かめ、違えば書かずに足す行を出す（§5-5 の逃げ道を既定の検査にする）。
  足す行の書き方は既存の 1 行 1 物か複数行かを周りに合わせる（tidepool は複数行・game-starter は `[]`）。
- schema の label「assets/ からの相対」は実際（ゲームの根から）とも案とも合わない。文言の段で直す所に足す（Studio のフォームに出る字）。

### 2. 生成物の名前・形と lint（観点 2）
- **`Shot`・`shots` は描き出しの「shot」と同じ字**（game-starter に `Shots.names`・project.json の `"shots"`・`make render SHOT=`）。
  `SoundNames.shots` と `Shots.names` が並ぶと AI が取り違える。engine のコメントの例が Shot でも、生成物の名前は別にする
  （例: enum `Sfx`/`Loop` と同じ字は型名と衝突するので `SfxName`・`LoopName`、または `Effect`・`Music`）。§5-3 で人へ出す時にこの理由を添える。
- 包み `shots(f) \ (ef - Sfx[Shot])` は collect と同じ形なので通る見込みは高いが、包む利点が小さい（呼ぶ所は starter の 1 行で、写経元になる）。
  包みをやめて enum と名前の関数だけ生成し、`App.withAudio(ws -> Sfx.collect(SoundNames.shotName, () -> events(ws)))` を starter に置く方が、
  §5-1 の試しの結果を待たずに進められ、生成する Flix が減る。包むなら TestSfxLoop と同じ場所に包みの試しを 1 本。
- pub-no-caller: 生成の `pub def songName`（や songs）は、BGM を登録したが鳴らしていないゲームで「外から呼ばれない pub」になり、
  直し方の文（pub を外すか消す）に従って AI が生成物を手で直す。対処は (a) 空の側（Song が 0 個）は enum も関数も出さない、
  (b) rules.flix の pub-no-caller に「生成物の先頭の 1 行を持つファイルは見ない」を足す（テンプレどうしで同じ本文なので 2 つへ同じ足し方）、の両方。
  Flix の空の enum・空の match に頼らない。verb-names は当たらない（is/has/get で始まらない）。
- `bin/fge audio` の「論理名の字がコードに無い」警告は、生成物に全部の字が入るので**常に黙る**（案は「互換」と書くが、使っていない音を見つける合図を失う）。
  audio は生成物を字の検索から外し、代わりに「生成物の case がゲームのどこかで使われているか」を見る（生成物の古さの検査と同じ所に足せる）。
- opt-in: starter に入れて配るなら新しいゲームは必ず持つので、opt-in で困るのは既存ゲームだけ。それで良い。
  ただし snd build が SoundNames.flix の無いゲームで登録した時に「`bin/fge snd sync` で名前の型を作れる」を 1 行出す（気づかない問題への手当て）。
  `"soundNames": {"mod", "file"}` の設定は要らない（YAGNI・schema と doc-shape に欄が増える）。名前は固定、要らないゲームはファイルを置かない。
- git に入れるのは選択ではなく必須（src に無いと clone 直後にコンパイルが通らない）。古さの検査は生成物の先頭の 1 行がある時だけ見る（retro3d の手書き `Sounds` などを触らない）。
  古さは警告でなく problem にしてよいか人へ（ずれても型は通るので、warning だと気づかれない）。

### 3. 分割と測りの比べる相手（観点 3・4）
- ①文言を先に入れる分割は賛成。ただし ① の文言に「snd build が登録する」を書くと ② が入るまで嘘になる。① は ② の有無に依らない字にする
  （「atelier/ の WAV は project.json の sounds の path にそのまま書けば鳴る。assets/ へ写す採用は人が Studio で行う。`bin/fge swap` は無い」）。② が入った時に 1 語足す。
- 測りは ① だけを入れた版をまず回し、②③ の要否をそのデータで決める（案の「①だけで 6〜9 呼び消える見込み」をそのまま確かめる段）。
  今の案は ①〜④ 全部の後に 1 回測るので、どれが効いたか分からない。
- 比べる相手が混ざっている: (1) の基準は C1・C2 の S1、(2) の基準は engine-bench-s2 の RPG・PF の S2、(3) は C1・C2。
  同じお題・同じ S1 終わりの写しで「今の main」を同じ回数回したものを基準にする（C1・C2 は版も hook の文言も違う。notes にも「その版の hook 文言は別の表現」とある）。
- 2 本ずつで「平均 ≤ 2」は 1 本の外れで決まる。各本の値を並べて書き、合否は「2 本とも ≤ 3 かつ平均 ≤ 2」のように外れに強い形にする。
  (2) 0 呼び・(3) 手書き 0 は良い線。(1) の数え方に「bin/fge guide time-audio」はゲームの側の口なので数えない、と明記する。

## 小さい点
- §2 の hooks.json の場所は `bin/lint-rules/hooks.json`（`agents-pack/bin/lint-rules/` は無い）。
- 登録の looping 判定（kind=bgm か loop_start_ms）は足りる。kind=ui は Shot 側、と 1 行書く。
- case 名の PascalCase 変換で `step_0` と `step0` が同じ `Step0` になる衝突も止める対象に入れる。
- 決まり（観点 5）: AGENTS.core.md に足さない・テンプレ 2 つだけ・layers.json 例外なし・engine の pub 追加なし・retro3d の `Sounds` と別名、は守れている。
  rules.flix の pub-no-caller に生成物の除外を足すのは「門を弱める」に当たるかを人へ（当たると見るなら 2-(a) の「空の側は出さない」だけで行く）。

## 人へ聞く点
1. atelier/ を指したまま出荷してよいか、Studio の採用は path を書き換えるのか assets/ の同じ茎へ写すのか（登録が書く path がこれで決まる）。
2. 生成物の名前（Shot・shots は描き出しの shot と衝突する。別名の候補から選ぶ）と、包み（shots/songs）を作らず名前の関数だけにするか。
3. 生成物の古さを problem（止める）にするか、pub-no-caller に生成物の除外を足してよいか。
