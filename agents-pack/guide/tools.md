### 道具（引いて使う）
summary: 道具（engine の版上げ・片付け・書き換え・配る・テープ・ダッシュボード）と言語の小道具
keywords: engine-upgrade, worktree, rename, tape, dashboard, refactor, Sort, TextSplit, Num.sqrt
> この節は `bin/fge guide <語>` で必要な行だけ引く（丸ごと読まない）

| やりたいこと | 使う道具 |
|---|---|
| 描き手（render_gl）を直した前後で、実機の GL の呼び出しの並び（関数・引数・戻り値・送ったバッファの CRC）が同じかを比べる | `FLIX_GE_GL_LOG=<ファイル>` で 2 回起動して diff（GL の backend だけ・engine の `docs/backend-parity.md` の「GL の呼び出しの並びを控えて比べる」） |
| engine の新しい版に上げる（「engine を最新に上げて」） | `bin/fge engine-upgrade TO=<版>`（配った engine の時。engine と JDK を取ってから上げる。版は `bin/fge status` の engine の行に出る） |
| `bin/fge status` に「engine <版> が出ています」「engine <版> が手元にありません」 | 前者は新しい版がある → `bin/fge engine-upgrade TO=<版>`・後者は flix.toml の版の engine が無い → `fge engines install <版>` |
| engine を作り直した後、版の番号が同じままゲームの engine の束（lib の fpkg と packages.lock の sha）を新しくする | `bin/fge engine-upgrade`（中身のハッシュが違えば入れ替える。lib の fpkg や packages.lock を手で替えない・束の置き場は engine の `docs/web-export.md` の「engine の作業場で書き出す時」） |
| 起こしたまま残ったプロセス（ヘッドレスの Chrome・http.server・ゲームのウィンドウ・消した worktree の常駐）を探して止める | `make strays`（このリポから起こして親のいない物だけ。人の普段の Chrome やアプリは拾わない）→ `make strays KILL=1`（`AGE` 分より古い物だけ。ps や pkill で名前から止めない） |
| たまった git worktree を片付ける（ディスクが減った） | `make worktree-gc`（main に取り込み済み・未コミット 0・未追跡 0・使っているプロセス無しの物を一覧に）→ `APPLY=1` で git worktree remove（枝は残す）。`make status` に本数と大きさ |
| Makefile のレシピや shell スクリプトから python3 を呼ぶ（macOS で `tool 'python3' not found` になる） | レシピは `$(PYTHON3)`（mk/common.mk）・shell スクリプトは `$(ENGINE)/bin/py3`（DEVELOPER_DIR が nix の apple-sdk を指す時だけ直して python3 を起こす。素の python3 は lint-forbid が止める） |
| 描き出しを続けて流すたびの JVM の立ち上げを省く（CPU の render・reference-check・会話の撮り） | `HEADLESS_RESIDENT=1`（窓なしのゲームを常駐・入口は `<名前>Job(req): Int32` と `jobs()`）・`bin/fge resident status` / `verify`。GPU で塗る入口（動画・見る 1 枚の `gpuJob`）は常駐を通らない（`FGE_GPU=off` の 1 枚だけ常駐）。何枚も見るなら `make render SHOT="a b c"` で 1 回の JVM に並べる |
| F8 のチケット・閉じる | `debug/annotations/` の README → `world.json`・`bin/fge tickets close` |
| 直しが別の不具合を生んだ率 | `bin/fge tickets stats`（前の直しの候補は `suspects`） |
| fpkg で配るライブラリの pub を替える・消す（「索引の外にもいる」と断られた時。外の使い手は直らない） | 同じ操作に `--allow-external` |
| record の欄の直の読み書きを口の関数へ替える（口が無ければ作る） | `bin/fge refactor field-to-accessor` |
| 欄の読みを別の引数の同じ欄へ（`w#x` → `res#x`） | `bin/fge refactor retarget-field` |
| 関数・型 alias・enum を別の mod へ移す（呼ぶ所・case の修飾名と use も） | `bin/fge refactor move --def Mod.f --to Mod2` |
| 関数・型 alias・record の欄の名前を替える（sed で替えない） | `bin/fge refactor rename Mod.f --to g`・欄は `rename --label x --receiver T --to y` |
| 宣言の effect の列（`\ A + B`）を足す・外す | `bin/fge refactor change-signature --def Mod.f --add-effect E`・`--remove-effect E` |
| 手で直した後に、書き換えの後と同じ確かめを流す | `bin/fge refactor verify`（`--with-tests` で verifyTests） |
| record の型に欄を足し、組み立てる所すべてに値を入れる | `bin/fge refactor add-field` |
| 同じ形の式をまとめて書き替える（lint の規則の直しなど） | `bin/fge refactor rewrite --from --to`・`--rule <規則>` |
| 式を関数に出す・同じ形の写しも呼び出しへ | `bin/fge refactor extract-function <範囲> --name Mod.f --all` |
| record の型に名前を付け、同じ欄の組の所を全部その名前へ | `bin/fge refactor extract-type-alias --name Mod.T` |
| `case _` を書き出す・record や case の欄・引数を足す・消す・替える | `bin/fge refactor --help` |
| ゲームを配る（Java の無い Mac・Windows・Linux・Steam Deck で遊べる形に。jar・JRE・起動を 1 本に） | `make dist-macos` / `dist-windows` / `dist-linux` / `dist-all`（置き方は engine の `docs/dist.md`・Deck は `docs/steam-deck.md`） |
| 重い処理を順に流す | `bin/fge heavy <コマンド>`（`--help`・`--status`・`--history`） |
| 作業場を別の版のエンジンへ一時的に向ける | `bin/fge use-engine <版かパス>`・戻すは `--restore` |
| 人に絵・動画・案を見せて選んでもらう | `bin/fge dashboard post <post.json>`（形は proposal.json と同じ・素材ごと main の作業ツリーの debug/dashboard/posts へ写し URL を出す。人は `make dashboard` で選んで返す） |
| 人の返事を拾う | `bin/fge dashboard inbox`（`--json`・他の worktree の分も `--all`）。直したら inbox が出した形で `bin/fge dashboard resolve <id>@<at>`（拾った後に出し直された返事は断って見せる） |
| 案を並べた静的な頁を作って渡す（ダッシュボードの外へ・返事は会話で受ける） | `reports/<名前>/proposal.json` → `bin/fge proposal build` |
| flow で撮った動画にスマホで注釈を付けてもらい、AI 向けのプロンプトにする頁を作る | sound-novel-starter の子では `make tape FLOW=e2e/tape.flow`（既定は縦の 1 本・PC と並べるなら `TAPE_VIEWS="phone pc"`・engine の `docs/migrate-diff.md` の「テープ」） |
| 選択肢で分かれた道ごとにテープを撮り、頁の分岐のグラフから隣の道へ移れるようにする | 結末ごとに同じ始まりの flow を 1 本ずつ書き、`make tape FLOWS="e2e/a.flow e2e/b.flow"`（中で `bin/fge tape --group debug/tape/a debug/tape/b` が tape.json の choices から branches を組む）。公開は `bin/fge tape publish debug/tape/a debug/tape/b`（1 つの URL の下に並ぶ） |
| テープを撮るのが遅い・分岐が多くて待てない | `make tape` はブラウザ版を `bin/fge export-web --reuse` で書き出す（写すゲーム・engine の束と jar・bin/fge の指紋が前と同じなら組まない。組み直させるなら `TAPE_WEB_REUSE=0`）。書き出しは録画と並べて裏で走り（ログは `$(TAPE_WEB)/export.log`）、分岐の flow も並べて撮る。同時に走るのは書き出しを含めて `TAPE_JOBS` 本（既定 2・今までの 1 本ずつは `TAPE_JOBS=1`） |
| テンプレートを当て直す・書き換える前と後で同じ flow を流し、前と同じ動きか（台詞・選択肢・変数・音の順・world の層の絵・古いセーブの読み戻し）を確かめる | sound-novel-starter の子では前の版で `make migrate-baseline`・新しい版で `make migrate-new`・手触りは `make migrate-video`（engine の `docs/migrate-diff.md` の「ゲームの make の口」） |
| 移行の記録を撮るのが遅い・flow が多くて待てない | `make migrate-new` は鍵を先に撮って違うコマだけ塗る（動画は要る時だけ `MIGRATE_VIDEO=1`・基準に上げる前は `bin/fge migrate fill`・engine の `docs/migrate-diff.md` の「ゲームの make の口」） |
| 移行の比べで「基準と新しい撮りの描き手が違う」と止まった・比べのコマを CPU と GPU のどちらで塗るか決めたい | 基準をその機械で `make migrate-baseline MIGRATE_OVERWRITE=1 MIGRATE_PAINT=gpu` で撮り直す（CPU なら `MIGRATE_PAINT=cpu`・engine の `docs/migrate-diff.md` の「ゲームの make の口」） |
| 作ったテープの頁を GitHub Pages に置き、URL をレビュワーに渡す | `bin/fge tape publish debug/tape/<名前> --repo <owner/name>`（既定は dry run。push は `--yes`・反映待ちは `--wait`・目印の無い置き場の初回は `--init`。テープは置き場の docs フォルダの下に置くので、Pages は枝の docs フォルダを出す形にする） |
| テープの動画が大きすぎて GitHub への公開（push）が `remote unpack failed` で落ちる（1 ファイル 100 MB が上限） | `bin/fge tape publish --yes` が 95 MB を超える動画を縮めて置く・古いゲームは Makefile のテープの写しを engine の `mk/tape.mk` の include に替える（`TAPE_X264`・`TAPE_AAC` はそこにある）（engine の `docs/migrate-diff.md` の「動画が大きすぎて push が落ちる」） |
| テープの置き場の一覧（README のゲームごとの見出し・`games/<game>.md` の日付と撮った版へのリンク）を、テープを置かずに作り直す | `bin/fge tape publish --reindex --repo <owner/name>`（一覧に無い過去の公開は `--seed-from debug/tape/published.jsonl` で埋める。古い置き方で根に置いたテープは docs フォルダの下へ移る） |
| 列を並べ替える（同じ鍵は来た順・並んだ入力でも速い） | `Sort.sortStableBy(鍵の関数, 列)`（標準の `List.sortBy` は二乗） |
| 字を区切る・行に分ける（ブラウザ版に正規表現を入れない） | `TextSplit.split(区切り, s)`・`TextSplit.lines(s)`（標準の `String.split`・`lines` は lint が止める） |
| 系・View の中で平方根・sin・cos・角（atan2）・π を使う | `Num.sqrt` / `Num.sin` / `Num.cos` / `Num.atan2` / `Num.pi` / `Num.tau`（`java.lang.Math` を呼ばない） |
| 面の中で光の向きや距離を計算する（平方根・長さ 1 にそろえる） | ShaderDoc の `math1` の `sqrt`（`UnOp.Sqrt`）・`ShaderDoc.lengthOf` / `normalized`（近い値で代わりにしない） |
| 系の中で sin・cos・pow を使う・系で IO を測る | `Num.sin`・`Num.cos`・`Num.asin`・`Num.log`・`Num.sqrt`・標準の `Float64.pow`・`Float64.exp`（ゲームの src の `unchecked_cast(… as _ \ {})` と `unsafe` は lint-forbid が止める・`App.launch` は純粋な `App[w, {}]` だけを受ける。系で IO を測る bench だけ `App.launchForBench`） |
| 関数・型の本文を読む・名前の一部で宣言を探す・ファイルの宣言の一覧（丸ごと読まない。理由は `/flix-docs`） | `bin/fge refactor show` / `search` / `outline` |
| show の本文に元のファイルの行番号を付ける・java を起こさず前の索引で search / show / outline を引く（直したファイルの答えに目印・usages などは断る） | `bin/fge refactor show <名前> --numbered`・`--cached` |
| 型 T を record のパターン（`let { a = … \| _ } = s`）で分解している所を欄を問わず全部 | `bin/fge refactor usages --receiver T --what pattern` |
| 直す前に周り（本文・呼び手・呼ぶ先・型）を 1 回で見る | `bin/fge refactor context <名前>`・呼ぶ先の木は `trace` |
| 名前の使われ所・呼び手を探す（grep より先に・読むのは道具が出した行だけ） | `bin/fge refactor usages <名前>`・欄を書く所だけは `--write` |
| 使われない pub・use を探して消す・pub を外す | `bin/fge refactor usages --unused` → `remove-dead`・`make-private`・`remove-use` |
