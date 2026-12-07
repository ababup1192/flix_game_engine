# art-skill-gate レビュー 3（読むだけ・opus）

対象: plans/art-skill-gate.md 第 3 版。実物で確かめた物: go/internal/rounds/rounds.go（snap・CheckNext・WriteSpriteSheet・LoadRules）、
go/internal/px/rounds.go（rounds.Run を呼ぶ）、go/internal/hooks/searchnudge.go（nudgeMark の置き場）・seen.go（sweepSessionMarkers）、
agents-pack/settings.json・codex-hooks.json、go/internal/syncagents/syncagents.go（settings は上書きせず prunetools.AddMissingHooks で足す）、Makefile の studio-parity。

## 点数: 85 / 100（前回 77）

review2 の上位 3 つは筋として全部入った。残る減点は「束」の定義の細部（名前の取り方が外れる形・束の中身が周ごとに変わる）、
rounds snap の複数枚の作り方の見積もり、状態の置き場とセッションの区切りの矛盾、log の掃除と混ざり。どれも実装前に 1〜2 行で決まる物。
配る AGENTS（AGENTS.core.md）へ足す案は無い。rpg-starter の案内も無い。減点なし。

## ① review2 の上位 3 つの確かめ

| 指摘 | 第 3 版 | 判定 |
|---|---|---|
| 1. 束を単位に・rounds snap に複数 sprite.json・合言葉と批評も束で 1 回 | 「周回の単位」節・案 2 の印「束の名前 × r1」 | 直った（細部は ② A・B） |
| 2. hook が名前を機械で決める・周で文を変える（r2 以上は黙る）・ベンチの r2 の扱い | 案 1 の 4 つの文・「ベンチで r2 の止めて聞くが来た時」 | 直った。--max を渡さず案内どおり止める、と決めたのは rounds.go の askAt の分岐と合う |
| 3. S1 の合否の線・hook 自身の log・状態の置き場・最初の走り | 「S1 の合否の線」「hook の状態の持ち方」 | 直った（ただし ② C・D） |
| 小（G）: 台本が無い時・px snap が rounds.Run を呼ぶ・WhyNot・LoadRules 必須・brief の写し方 | 案 1・案 2 に反映 | 直った |
| E: 配線の組・codex に Bash の組が無い・既存ゲームへの届き方 | 「配る配線」節 | 直った。届き方は sync-agents の AddMissingHooks が新しい組を足す実物があるので、それを名指しすると確か |

## ② 新しい穴

### A. 束の名前の取り方が外れる形（中）
- `python3 <x>.py` の x だけを拾う決めだが、AI がよく打つ形は `cd tools && python3 gen.py`・`python3 - <<'EOF'`（heredoc）・`python3 -c '…'`・`uv run gen.py`・`python gen.py`。
  heredoc と `-c` には x が無い。この時の名前（例: 変わった sprite.json の先頭のファイル名・`bash-<時刻>` は不可＝周が割れる）と台本（heredoc は台本のファイルが無いので sprite.json 自身）を決める。
- 同じスクリプト名で別の仕事（午前は敵、午後は主人公を同じ gen_sprites.py で）を描くと、同じ束に周が積まれ、r2 以上で黙ったまま新しい絵に知らせが出ない。
  「束の中身が前回の束と 1 枚も重ならない時は新しい作業として扱い、文に `--new` を入れる」のような区切りを 1 行。

### B. 束の中身が周ごとに変わる（中）
- 「束の中身 = 前回の指紋と違う sprite.json 全部」だと、r1 は 7 枚・直した r2 は 2 枚になり、r1.png と r2.png が別の物を並べたシートになる。askAt の「r1 と r2 のどちらが良いか」が比べられない。
- 決める事: 束の中身は「その名前でこれまでに変わった sprite.json の和（並びは固定・名前順）」にし、知らせの snap の引数は毎回その全部。hook の状態に束ごとのファイルの一覧を持つ。

### C. rounds snap の複数枚は「WriteSpriteSheet を枚数分呼んで縦に積む」では済まない（中・見積もり）
- WriteSpriteSheet は PNG を outPNG へ直に書く作り（image を返さない）。縦に積むには「image を作る関数」と「書く関数」に分ける小さな作り替えが要る。
  幅の違う sprite（zoom も 2 か 4 で枚ごとに変わる）を積むので、全体の幅は最大の幅、背景で埋める。費用の「小〜中」に入れて書く。
- シートに文字が無い（rounds に字を描く道が無い）。7 枚並ぶと批評の担当がどれがどのファイルか分からない。snap の出力に「上から順に a・b・c…（コマ数）」を 1 行ずつ出す、と書く。
- 引数: 今は位置引数ちょうど 3 つ。「最後が台本・間が全部 sprite.json」にするなら、2 枚以上の時は全部 *.sprite.json であることを確かめる（PNG・WAV を混ぜたら断る）。px snap は rounds.Run へ args をそのまま渡すので影響は無いが、Usage と rounds_test に複数枚の 1 本を足す。
- restore は台本しか戻さない。python の束は流し直せば戻るので良いが、Write の道（台本 = sprite.json 自身）が 2 枚以上になることは A の決め次第で起きる。束が Write の道なら 1 枚に限る、で良い。

### D. 状態をゲームの根ごとに持つのと「セッションの最初の走り」が噛み合わない（中）
- 状態は根ごとで長く残るので、2 回目のセッションの最初の走りを見分けるにはセッション ID を状態に持つ必要がある（書かれていない）。
  持たないと「セッションの最初は取るだけ」が実装できないか、前のセッションの指紋と比べて人が手で直した絵に知らせが出る。状態に {session_id} を 1 つ持ち、違えば指紋を取り直すだけ、と書く。
- 担当（agent_id）は log には要るが状態の鍵には入れない、で第 3 版と矛盾しない。

### E. <cache>/fge/art-nudge/ の掃除と log の混ざり（中）
- 根のハッシュごとのフォルダはベンチの作業フォルダ（毎回新しい根）の数だけ増え、消されない。searchnudge も消していない（seen.go だけ MarkerTTLSec で掃除）。
- log が 1 本（<cache>/fge/art-nudge/log）で、行に根もセッションも無い。ベンチを 2 本並べる（java 2 本まで）と行が混ざり、回ごとの数が取れない。
- 勧め: 状態と log を**ゲームの根の中**（例 `<根>/build/art-nudge/`、ゲームで git の外になっている置き場を確かめて）に置く。ベンチの作業フォルダと一緒に残り・一緒に消え、回ごとに数えるのにも根で分ける手間が無い。
  cache に置くなら、行に根とセッション ID を入れ、seen.go と同じ寿命で古いフォルダを消す、と書く。

### F. 配線の細部（小）
- 新しい hook の口（bin/fge hook-art-nudge のような名前）・hooks.json の新しい節（every・間引き 600 秒・見る置き場 atelier/・assets/）・dispatch への登録を「種類」に 1 行。間引きの 10 分は hooks.json の値にする（コードに埋めない）。
- 既存ゲームへは `make sync-agents` が prunetools.AddMissingHooks で新しい組を足す（settings は上書きしない）。計画の「配り直してから走らせる」はこれで足りるので、名指しすると確か。
- Studio の NewGame.flix は sync-agents の出力と突き合わせる（studio-parity。今は凍結で門の外）。settings.json の中身が parity の対象かを実装の時に 1 回見る、と承認の項目の下に 1 行。
- Write|Edit の sprite.json では hook-art-edit（lint-sprite）と新しい知らせが同じ手で 2 通出る。文が重ならないよう、知らせは「次の 1 手」だけにする、で良い。

### G. 小さな点
- 「r1 済み・批評が無い: 1 回だけ」は 10 分の間引きと別の数え方。状態に「批評なしを知らせた」印を持つ、と書く。
- S1 の合否「知らせの次の 3 手」は log（hook）と jsonl（手）をまたいで数える。log に tool_use_id か時刻を入れて jsonl と突き合わせる、と測りに 1 行。

## ③ 採点の内訳

| 軸 | 点 | 一言 |
|---|---|---|
| 事実と目的 | 19/20 | 表・注意・目的 1 行は良い |
| 打ち手の筋と既存の口との重なり | 22/25 | 束・周の文・入口 1 つは良い。名前の外れと束の中身の揺れ（A・B） |
| 仕様の詰め（状態・配線・単位） | 15/20 | セッションの区切り・掃除・log の混ざり・WriteSpriteSheet の作り替え（C・D・E） |
| 測りと合否 | 17/20 | 合否の線が入った。log と jsonl の突き合わせが 1 行足りない（G） |
| 種類・承認・規約 | 12/15 | 承認の分け方は良い。hook の口・hooks.json の節・AddMissingHooks・parity の名指しが無い（F） |
| 計 | 85/100 | |

## 直すべき上位 3 つ
1. 束の定義を詰める: heredoc・`-c`・`cd && python3` の時の名前と台本、同じスクリプト名の別作業の区切り（`--new`）、束の中身は「その名前で変わった物の和」に固定して r1 と r2 のシートを比べられるようにする（A・B）。
2. rounds snap の複数枚を「image を作る関数と書く関数に分ける作り替え・幅をそろえて縦に積む・上から順のファイル名を出力に出す・2 枚以上は sprite.json だけ」と書き、費用に入れる（C）。
3. 状態と log をゲームの根の中（build/ 等）へ移すか、cache に置くなら session_id と根を持たせ寿命で掃除する。状態に session_id を持ち「最初の走りは取るだけ」を実装できる形にする（D・E）。
