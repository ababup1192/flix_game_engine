# talk-discovery レビュー 2（第 2 版・読むだけ・2026-12-07）

照らした物: docs/api-digest/engine_world.md（Yarn・YarnRunner・UiDialog・UiMenu・SceneSeq・SaveManager・Persistence・SaveFormat）・docs/modules/{ui,time}.md・docs/snd-ops.md・templates/tidepool-starter/art/sfx.snd.star・templates/game-starter/src・go/internal/doclookup/{guide,index,pluginhint}.go・go/internal/agentdocs/core.go・go/internal/syncagents/syncagents.go・go/internal/yarn/run.go・go/internal/plugins/add.go・~/Desktop/engine-bench/spike/b/AGENTS.md。

## 点数: 76 / 100（第 1 版 60）

review1 の 5 点はどれも受けて直してある（3.0 で「自前の方が速い」を認めた・summary の末尾に行き先・`--no-vocab`・plugin.md との合わせ・測り方の 3 段と 2 本）。残りは「文面が実際の出力でどう見えるか」と「判定表の抜け」。

## 1. 文面は実在する口・書き方と合っているか

合っている物（確かめた）:
- `bin/fge guide talk` は節の id（`guide talk` は節の本文を全部出し、字数で切らない）。summary の行き先として正しい。
- `writePluginHint` の文言「Plugin talk（engine 同梱）を使う: `bin/fge plugin add talk`」・engine 種類の `plugin add` が 1 行で終わること（add.go `Lines()`）。
- `bin/fge yarn build assets/talk --no-vocab`: `--no-vocab` は位置を問わず読む（run.go の引数の読み）。vocab.json が無い時の文言も計画の引用どおり。
- `YarnRunner.step`・`Event.Line` / `Event.Choices` / `Event.Command`・`YarnRunner.isOpen`・`UiDialog.isOpen`・`UiDialog.openWith`。
- セーブの行: `SaveManager.write(slot, data)` / `read(slot)`・`saves/slot{N}.json`（`slotPath`）・`Saveable`・`Persistence.save` / `load`・`SaveFormat.make(名前, 版)` + `saveValue` / `loadValue`。すべて api-digest にあり、引数も合う。
- `.snd.star` の行: `snd.write_spec`・`version`・`target`・`kind`・`style: free`・`channels: mono`・`voices` の `at` / `ops`・`op.pulse(hz, ms)`・`op.env(attack_ms, decay_ms)`・`op.normalize(lufs)` は docs/snd-ops.md と tidepool の台本に合う。

合っていない・見え方が違う物:

| # | 事実 | 直し方 |
|---|---|---|
| 1 | **talk の新しい行は `guide 会話` で後ろ半分が切れる**。語の問いの当たりは 1 行 200 字で切る（docsearch.json `maxChars: 200`・guide.go `clip`）。提案の行は表示の形（`[guide:talk] a → b`）で 283 字になり、200 字目は「歩く・！・操作止めは `<<名前>>」で切れる。**正直に書いた「動かすのはゲームのコード」と `isOpen` の所が、B の 25 手目と同じ問いでは見えない**。セーブの行・snd の行（約 400 字）も同じ | 1 行を 180 字以内にして 2〜3 行に分ける（例: ①会話の台詞・選択肢・分岐 → `*.yarn` → `YarnRunner.step` の `Event.Line` / `Choices` ②会話中の歩く・！・よける → 台本は `<<名前>>` だけ・動かしてから次へ進むのはゲーム（下の #2）③会話中に移動を止める → `YarnRunner.isOpen`）。snd の行は書式の最小形だけを行に、op の一覧は「`docs/snd-ops.md`」へ |
| 2 | **engine に「1 つ終わるまで次へ進まない」部品が既にある: `SceneSeq`**（engine_world。`start(cuts)`・`tick(perform, idle, dt, s, w)`・perform が `Running` / `Done` / `Skip` を返す・docs/modules/time.md「イベントシーン(カット列)を世界の状態を見ながら順に演じる」）。review1 と第 2 版の「命令で止まる仕組みは sound-novel-starter にしか無い」は言い過ぎだった（Yarn とつないだ物が無い、が正しい）。YarnRunner の出来事を cut にして SceneSeq で流せば、歩き終わるまで次の台詞を出さない形がデータ（行）だけで示せる | talk.md に 1 行: 「会話中のイベント（歩く・！・よける）を 1 つずつ終わるまで待って流す → `YarnRunner` の出来事を cut にして `SceneSeq.tick`（perform が歩き終わりで `Done`）」。docs/modules/time.md の SceneSeq の行に「会話中のイベント」の語を足す（`module 会話` で出るように）。**3.E（copy 種類 `talk-event`）はこの行の効きを見てから**へ下げる。つないだ例は無いので「つなぎ方の例は無い」と書くか、書けないことは書かない |
| 3 | **`UiMenu` と `UiDialog.apply` は ui.json（UiStore）の画面向け**。UiMenu の口は全部 `listPath` と `UiStore.UiWorld` を取る。game-starter の src（Controls・Game・Main・Res・View・World・ZOrder）は UiStore も ui.json も使っていない。「選択肢は UiMenu」は担当を ui.json の導入へ迷わせる | 「選択肢の窓 = ゲームが選んでいる番号を持ち、View で描く（UiMenu は ui.json の画面だけ）」「窓 = `UiDialog` の `openWith`・`advance`・`visibleBody` を View で描く（`apply` は ui.json の画面だけ）」と書き分ける |
| 4 | **talk.md に 2 つ目の表（台本で書ける物 / ゲームのコードが書く物）を置くと、見出し行も行として索引に入る**。agentdocs は `| やりたいこと |` で始まる行だけを見出しとして外す（core.go:91・161）。`[guide:talk] 台本（*.yarn）で書ける物 → ゲームのコードが書く物` という意味の違う行が出る | 書き分けは表にせず地の文（節の本文）にする。`guide talk` の節では全部出て、語の問いの当たりには混ざらない。語の問いに出したい中身は #1 の分けた行で出す |
| 5 | **summary の語で guide の末尾の案内が会話と関係の無い問いでも出る**。`writePluginHint` は問いを空白で切り、2 文字以上の語が summary の部分文字列なら出す。案の summary には「ゲーム」「コード」「名前」（名前つき）「歩く」「書く」「演出」が入る。`guide ゲーム`・`guide 名前`・`guide 演出` でも Plugin talk の案内が出る | summary は会話に固有の語と行き先だけにする。例: `NPC の会話・台詞の窓・複数ページ・はい／いいえ・分岐を台本 *.yarn で → bin/fge guide talk`。正直な書き分け（演出はゲームのコード）は guide の行（#1 の②）に任せる |
| 6 | snd の行が `templates/tidepool-starter/art/sfx.snd.star` を指す。これは engine の templates を読みに行く 1 往復そのもので、§4 の 7「engine へ行った回数」を増やす側 | 行の中の最小形で足りるようにし、実例のパスは外すか「書式は `docs/snd-ops.md`」だけに。§4 の 7 で「engine へ行った」を何で数えるか（ENGINE の下のファイルを cat / grep / Read した回。`bin/fge guide` 等の道具の出力は数えない）を先に書く |

## 2. 判定表と捨てる条件は 2 本で決められる形か

まだ決められない。抜けは 5 つ:

1. **段 1 の「`guide` の出力の talk 節を読んだ」は基準でも成り立つ**。B は 25 手目で `[guide:talk]` の行を見ている。これを段 1 に数えると打ち手なしでも段 1 が通る。段 1 は「`bin/fge guide talk`（節の本文）を叩いた、または**新しく足した文字列**（Plugin talk の行・言い直した行・SceneSeq の行）が tool_result に出た後に Yarn の口を叩いた」に絞る。
2. **捨てる条件 1 の「同じ設定の対照」は計画に無い**（対照は「余力があれば」）。表の「効いた」は B（19.6 分・65）を基準にしている。条件 1 も B を基準に書き直す（+30% = 25.5 分・85 応答）。
3. **表の抜け**: 2/2 で至り、分・応答は +30% 以内だが、Yarn の詰まりが 1/4 を超えて 1/2 以下の時がどの判定にも入らない。「効いた（ただし詰まりの多い所を次の行で直す）」か「一部効いた」に入れる。
4. **1/2 の扱いが 2 か所で食い違う**。§4 の回数は「2 本が割れたら 3 本目」、表は「2 本のうち 1 本が至る → 一部効いた」。どちらか 1 つにする。おすすめは表の方（1/2 は一部効いたで止め、summary の語を直して次の 2 本）。3 本目を足すなら「3 本のうち 2 本」の判定を表に書く。
5. **+30% の比べ方**: 2 本の「両方とも」か「平均」かを書く。rpg-starter を消すことで S1 は下がる方へ動く（§5）ので、+30% は甘い側に立つ。両方とも、にしておく。段 3（`YarnRunner.` が src に入る）が `[check] OK` の後になる場合もあるので、段を数える区切りを「最初の `[check] OK` か開始 40 分の遅い方」と書く。応答の数え方（tool_use の通し番号）は走らせる前に基準 2 本で出し直し、notes に数を書いておく（今は「出し直す」とだけある）。

## 3. guide の行の追加は「配る AGENTS には足さない」に反しないか

反しない。ただし 2 つ条件がある:

- `agents-pack/guide/*.md` の**表の行**は、ゲームの AGENTS.md の本文には入らない。`bin/fge guide` が実行時に engine の md から索引を作って出す（index.go `guideItems`）。道具の出力として扱ってよい。
- ただし、ゲームの AGENTS.md（sync-agents が組む）には節ごとの 1 行「`bin/fge guide talk` — <summary>（N 行）。語: <keywords>」が入る（B の AGENTS.md:89）。つまり **talk.md の `summary:` と `keywords:` を直すと配る AGENTS が変わる**。行を足すと「（7 行）」の数も変わる（次の sync から）。
  - 決まり: talk.md の `summary:`・`keywords:` の行は触らない（計画に 1 行書く）。行の数が変わるのは避けられない。本線へ入れる時に人へ一言伝える。
  - スパイク: ゲームは B と同じ engine（本線）で作り、その後で `ENGINE=` を worktree へ向ける。worktree から作ると AGENTS.md の行の数が B と変わり、差が 1 つ増える。
- sync-agents は 80 字を超える行の数を知らせる（止めはしない）。#1 で行を分ければ増える数も小さい。

## 4. 走らせてよいか

**#1〜#5 と §2 の 1・2・4 を直してから走らせてよい**。どれも計画と行の文面の直しで、java も Go も要らない。第 3 回のレビューは要らない（親が直した所を照らせば足りる）。
特に #1（行が 200 字で切れる）と #3（UiMenu）を直さずに走らせると、「見たのに採らない」の原因が文面の見え方に混ざり、結果を読めなくなる。

## 残る上位 3 つ

1. 行を 180 字以内に分ける（200 字で切れ、正直に書いた後ろ半分が `guide 会話` で見えない）。
2. SceneSeq の行を足し、UiMenu・`UiDialog.apply` は ui.json の画面だけ、と書き直す（game-starter は ui.json を使わない）。
3. 判定: 段 1 を「新しい文字列か `guide talk` の節」に絞る。捨てる条件 1 の比べる相手を B にそろえる。1/2 の扱いを 1 つにする。
