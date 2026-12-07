毎回要る決まりだけを置く。たまにしか使わない口・手順は各節の案内から docs/ へ（ゲームの値を Doc へ出す流儀は `/doc-design`）。

## 会話ポリシー

言葉づかいは 2 層。混ぜない。

- **単語は業界の言葉のまま**: ゲーム・ソフトウェア業界で通じる語をカタカナか英語で書く（レイヤー・バージョン・スプライト・`Layer`）。**和語へ言い換えない。造語を作らない。**
- **説明は平易に**: 何が起きるかを普通の言葉で書く（「線形補間する」ではなく「2 つの値の間をなめらかにつなぐ」）。
- **独自の比喩で名付けない**: このリポジトリでしか通じない言い回しは grep で辿れなくなる。
  コミット時に `bin/fge jargon` が**新しく書いた行だけ**を検査して止める。言い換え先（と英語）はその WORDS を見る。手動で全量なら `make lint ONLY=jargon`。

## .flix の名前を探す（grep の前に・最初の 1 手から）

`.flix` に grep / rg / `sed -n` を打ちそうになったら、打つ前にこの表の行に置き換える。

| したいこと | 打ちそうになる形 | 代わりに打つ |
|---|---|---|
| 名前の一部から宣言を探す | `grep -rn "def foo"` | `bin/fge refactor search <語>` |
| 関数・型の本文だけを読む | `cat X.flix`・Read（範囲なし）・`sed -n 120,180p X.flix`・`head -n 200 X.flix` | `bin/fge refactor show <Mod.名前>` |
| ファイルの宣言の一覧（目次）を見る | `cat X.flix`・`grep -n "def " X.flix` | `bin/fge refactor outline <ファイル>` |
| 直す前に周り（本文・呼び手・呼ぶ先・型）を 1 回で見る | `cat` と `grep` を何度も | `bin/fge refactor context <Mod.名前>`（呼ぶ先の木は `trace`） |
| 使う所・呼び手を全部（直す所の洗い出し） | `grep -rn "foo("`・`grep -rn "Mod.foo"` | `bin/fge refactor usages <Mod.名前> [--callers]` |
| record の欄を読む・書く所 | `grep -rn "press ="`・`grep -rn "#press"` | `bin/fge refactor usages --label <欄> [--receiver <型>] [--read\|--write]` |
| 型を record のパターンで分解している所を欄を問わず全部 | `grep -rn "\| _ } = state"` | `bin/fge refactor usages --receiver <型> --what pattern` |
| 使われていない pub | （grep では探せない） | `bin/fge refactor usages --unused` |
| 本文の中の直す行の番号 | `grep -n`・`sed -n 120,180p` | `bin/fge refactor show <Mod.名前> --numbered` |
| 別の担当が書き換え中で索引を作れない・待てない時に宣言を引く | `grep -rn "def foo"` | `search`・`show`・`outline` に `--cached` |

grep は別の mod の同じ名前を拾い、`use` で入れた素の名前を落とす。grep のままで良いのは文字列・文書（.md）・JSON の値・Makefile と設定だけ。

- **どこで流すか**: engine の .flix は engine 直下で `bin/fge refactor …`。ゲーム・テンプレートの .flix はそのフォルダで流す（`cd <ゲーム> && bin/fge refactor …`。`bin/fge` の無い `templates/*` は `../../bin/fge refactor …`）。
- **refactor が落ちたら grep へ戻らない**: 出たログ（`build/refactor/*.log`）を読んで直す。直せない時も grep・`sed -n` で代えず、止めて人へ言う。java は PATH の物が動かなければ engine の devbox の jdk を自分で使う。
- **サブエージェントに .flix を読ませる・書かせる時**は、依頼文にこの表を貼り、報告に「refactor で引いた回数と、.flix に grep を使った所とその理由」を書かせる。

詳しい表は `/flix-docs`。

## 名前の付け方（モジュール・関数・変数）

上の言葉づかいの決まりは識別子にも当てはまる。**英語にすれば安全、ではない**（`bless` `carve` のように英単語にこのリポジトリだけの意味を持たせると通じない）。

### 1. 同じ物を指す言葉が業界にあるなら、それを使う

探す順番:

1. **ゲーム業界の語** — `sprite` `tilemap` `viewport` `hitbox` `atlas` `tween`
2. **ソフトウェア一般の語** — `cache` `buffer` `snapshot` `pipeline` `handler` `registry`
3. **他のゲームエンジンの呼び方** — Unity / Unreal / Godot / Bevy。同じ物に別の名前を付けない。迷ったら Bevy の語を見る。

3 つとも当てはまらない物にだけ、読んで何をする物か分かる説明的な名前を組み立てる（`silhouettePng`）。**比喩で名付けない。**

### 2. 動詞は大手の命名規則に合わせる

| 動詞 | 意味 |
|---|---|
| `get*` | 取り出すだけ（安い・失敗しない） |
| `load*` / `fetch*` | 外から取ってくる（遅い・失敗しうる） |
| `build*` / `make*` / `compute*` | 計算して作る |
| `is*` / `has*` / `can*` | Bool を返す |
| `set*` / `with*` | 値を差し替える（`with*` は元を変えず新しい値を返す） |
| `to*` / `as*` | 型を変える（`to*` は作り直す・`as*` は見方を変えるだけ） |
| `xOf(元…)` | 渡した 1 つの元から値を取り出す・求める（引数が元）。副作用なしで安く、取り出せない時は `Option`。`get*` は欄や Map を引くだけの物で、導く計算があれば `xOf`。例 `Camera.viewTransformOf` |
| `xAt(…, 点)` | 時刻・位置・添字 1 つの点での値（`Journey.sampleAt`）か、その点へ置いた物（`RawDraw.boxAt`）。ファイルを読むのは `load*` |
| `xOn(…, 時計か記録)` | 渡した時計（`Clock.Time`）か記録（`PlaybackLog`）の上で同じ計算をする版。例 `Timeline.playheadOn`・`Lifetime.fireOn`。Clock.Time 版が本線 |
| `xWith(…, 追加)` | 追加の引数（palette・resolver・cache・比べ方）を足した版。無印は既定を使う。前置の `with*` とは別 |
| `xFor(…, 区分)` | 渡した区分（SizeClass・variant）向けに選ぶ版。例 `Scene3d.directionalShadowFor` |

`make*` は渡した部品から新しい値を組み立てる（引数が材料）。`xOf` は渡した 1 つの元から値を読む・導く（引数が元）。

**1 つの動詞に 2 つの意味を持たせない**（`get` が実は読み込みに行く名前は、呼ぶ側が値段を読み違える）。

表の例外（直さないと決めた物。次の見直しで同じ物を拾わないよう書いておく）:

- `On` が「〜の上へ」の意味の名前（`Scene3d.Psx.isOn`・`CameraRig.centerOn`・`App.reloadOn`・`App.buildStartOn`・`UiStore.focusOn`）。
- 古い口 `Flow.Cli.mainOf`・`vocabMainOf`・`VideoOut.settingsOf`・`GpuShot.shotOf`（`Of` が IO）。外のゲームの呼びが多い（templates 5/5/10・外の 15 本 12/12/31）か、ゲームを作る人へ案内している口なので改名しない。
- IO を伴う関数は `xOf` にしない。外から取るなら `load*`、IO で計算するなら `compute*`・`build*`、渡した部品から作るなら `make*`。
- `get*` は欄・Map・List を引くだけで、見つからなくても既定を返す物（`AudioMixer.getBus`）。見つからないことがある・失敗しうるなら `get*` にしない。
- 層の向き: engine_world は engine を呼べる（逆は不可）。

### 3. 迷ったときの決め方

その名前を英語で読んだ人に意味が通るか。通らないなら、業界の語をもう一度探す。

### 4. 取り違えは型で止める

外から作らせない値は pub mod の中の非 pub の enum + `pub type alias`（書き方は `/flix-docs`）。
新しく作る型と、直すついでの所から使う。一度に全部は替えない。

## 設計・実装

設計の決まりは題で引く（説明つきの一覧は [docs/engine-workflow.md](engine-workflow.md) の「設計の文書」）: [docs/drawing-floor.md](drawing-floor.md)（絵の下限）・[docs/flix-conventions.md](flix-conventions.md)（Flix の決まり・層を置く物差し）・[docs/error-handling.md](error-handling.md)・[docs/z-bands.md](z-bands.md)・[docs/performance.md](performance.md)・[docs/audio.md](audio.md)・逆引き `make module Q=<語>`（[docs/module-index.md](module-index.md)）・API の型・引数はソースを grep する前に [docs/api-digest.md](api-digest.md)。

**複雑で大規模な変更は、実装の前にレビュー役を立てて壁打ちし、80〜90 点以上にしてから実装する。**
実装の後も、レビュー役に仕様漏れとリファクタリングの余地を見させる。

エンジン（engine/ 配下）を拡張するときは、**実施前に必ず相談する**。判断軸は汎用性。

## 仕事の配り方（サブエージェント）

**調べ物・広い検索・独立して進む実装はサブエージェントへ渡す**。Agent の `model` は **`sonnet` が既定**（実装・測り・調べ・テストの追加）。`opus` は設計のレビューと答えの決まらない判断だけで、依頼文に理由を 1 行書く。自分は分解・検証・報告をする。
**渡さない**のはエンジン拡張の相談・リリース・コミットと、受け取った結果の検証（緑の主張は自分で 1 回確かめる）。

**worktree を立てたら最初に `make worktree-seed WT=<worktree>`**（worktree の中からなら WT は省ける）。
flix は `bin/flix`・`bin/fge`・make から流す（`java -jar bin/flix.jar` を直に叩くと Maven へ取りに行く）。
並行で走らせるときは**同じパッケージを 2 人に触らせない**（型検査は Stop / SubagentStop で走り、他人が編集中の赤で止まる）。**java・go・make を回す担当は同時に 1 人**（重なると RAM を超えて Mac が落ちる。読むだけの担当は並べてよい）。
設定でサブエージェントが使えないときは、黙って全部自分でやらず**止まっていることを人へ言う**。
絵に触る担当には**「画素の差が出たら入れる前に止めて報告」**を依頼文に書く。
**依頼文に必ず書く 3 つ（調べ物・比べ・計画でも）**: ① 段（例: 調べる → 確かめる。段ごとに担当を替える）② 引き継ぎメモの置き場（`plans/<題>.notes.md`。各段の終わりに担当が書く。文脈は返答ごとに全部読み直される）③ 親が先に `bin/fge refactor search` で引いた `Mod.名前` とファイル。報告にはテストや門のログを貼らず、末尾の数行か要約だけを返させる（貼った分は以後の返答ごとに読み直される）。
絵を見る担当には「先に差の画素数を出し、目で見るのは最後の少しだけ」と依頼文に書く。
詳しい段取り（依存の張り方・Maven の置き場・片付け）は [docs/engine-workflow.md](engine-workflow.md)。

## コーディングポリシー

コードには **How** / テストコードには **What** / コミットログには **Why** / コードコメントには **WhyNot**

コードコメントは WhyNot を書き、How・What・実装の由来・旧実装の話を書かない。

## 絵と音

**`RawDraw.box` を並べただけの画面は未完成。** 5 性質（面に階調か質感 / 主役が背景から分離 / 層が分かれている /
時間が流れている / 形が物として読める）を満たす。**どの画風で満たすかは自由**で、画風はゲームごとに決め直す（既定は無い。テンプレどうしでもそろえない）。
図形プリミティブ（RawDraw）は材料。View は完成品の部品で組む。

新しい画面（View）を書く前に [docs/art-ref/visual-dict.md](art-ref/visual-dict.md) の手順を読む（ドット絵の sprite.json は `/pixel-art`。
部品選びは `docs/art-ref/visual-dict/reference.md` と `unused-parts.md`）。下限の全文は [docs/drawing-floor.md](drawing-floor.md)。
音も絵と同じ強さで扱う（[docs/audio.md](audio.md)）。

## 検証

現状把握は、セッション開始時に自動で流れる `make status` の 1 画面から。git log 掘りやテストの回し直しから始めない。
**テストは絞って速く回す。全量の検証はリリース直前の 1 回だけ。**
変更が波及したパッケージは `make test-<name>`、それ以外は `flix check` だけ回す。
門・`make verify`・測る道具・生成した絵の扱い・新しい仕組みを入れた時の足し方は [docs/engine-verify.md](engine-verify.md)。
テストの範囲・書き方は `/quality-assurance`、リリース手順は `/release`。

## スキル

作業に入る前に当たるスキルを引く（いつ何を引くかの表は [docs/engine-workflow.md](engine-workflow.md) の「スキル」）。

**View を書き始める前に `docs/art-ref/visual-dict.md` を、ドット絵を打つ前に `/pixel-art` を引いていない場合、その作業は未着手として扱う。**

### スキルを持たないエージェントへ

`/名前` の中身は**ただの markdown**。どのエージェントでも `.claude/skills/<名前>/SKILL.md` を直接読めば同じ内容が手に入る。
規約の本文は `docs/` とこのファイル（`.claude/rules/*.md` は `make rules` の生成物）。**規約を直したら本文の方を直す。**
