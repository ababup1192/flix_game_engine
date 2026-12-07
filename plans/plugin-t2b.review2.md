# plugin-t2b 第 2 レビュー（opus・12-07）: 84 点（前回 76）

6 点は決めとしては全部埋まった（stage-engine へ足す・pluginhint/cmd_plugin を変更一覧へ・Add へ統合・CRLF そろえ・二重 mod の 3 決め・入れ子ごと写す）。.flix の変更 0 も保たれている。
残る減点は「補足が本文より優先」の形で、本文の古い行が実装の人を逆へ連れて行く所が 4 か所あること。

## 直さないと実装に入れない所（本文を直す）
1. **本文の古い行が補足と逆**: §2.1 の表が `src/Plugin/*.flix`・`test/*.flix`（平ら）のまま／§5・§8 段 2 が `AddCopy`（補足は `Add` に統合）／§8 段 1 と §7 が「plugins/ が入るか確認」「配布設定を足す場合も」（確認済みで足すと決まった）／§2.2 表の最後の行は「先に在れば触らない」との関係が書かれていない。補足を本文へ溶かし、補足の節は消す（表を読んだ人は §2.1 の表どおり平らに写す）。
2. **AGENTS.core.md の行が §4・§7（今回直す）と §9 問い 5 の推し (a)（次のリリースへ回す）で逆**。補足の §7 の変更一覧には AGENTS.core.md が無い。どちらかへ揃える。なお Makefile:1331-1345 では Studio は凍結中で check-agents-parity は release-verify の門から外れているので、問い 5 の前提（Studio の一致を待つ）を書き直すと (b) で済む可能性が高い。
3. **統合 `Add` の出力が未定義**: 連鎖に engine と copy が混ざる時（copy の子＋engine の親）の 1 行目、「次: 2」の usage はどの Plugin の物か（頼んだ物だけ、と書く）、5 行の上限を連鎖でも守るか。今の engine 種類の 1 行「src は写しません」は copy が混ざると誤り。
4. **「ファイルは全部一致・project.json に名前が無い」の動き**: plugin-samples の 3 本はまさにこの形（手で写して宣言していない）。「済み」で終えるのか宣言だけ足すのかを決め、テストを 1 本足す（推し: 宣言だけ足し「写し済み・宣言しました」の 1 行）。

## あると良い所
- `plugin check` が隠しファイルで止める決めは、mac の engine 作業で `.DS_Store` が plugins/ に落ちると常に赤になる。check は `.DS_Store` を無視するか、`Add` は `*.flix` だけ拾い他は黙って飛ばす、と書く（Add の振る舞いが今は書かれていない）。stage-engine はフォルダを中身ごと運ぶので `.DS_Store` も配られる点も同じ。
- 古い engine の文言の出どころ: T2a は未リリース（tag 無し）で、`bin/fge` と engine の plugins/ は同じ束で配られるので、「新しい fge＋plugins/ の無い engine」は `--engine` 指定・`lookupEngine` が engine を見つけられず `repoRoot()` へ落ちた時くらい。`cmd_plugin.go` は `lookupEngine` の結果をそのまま使うので、`Load` が空＝「plugins/ が無い」と出すと engine を見失った時も同じ文になる。engine の根（mk/common.mk）が見つかったかを先に分けて言うと誤誘導しない。<版> の取り元（Makefile の VERSION か）も 1 語書く。
- `--force` は「差のあるファイル」だけで、二重 mod・templates の下・project.json が壊れている止めは越えない、と 1 行。
- templates の下の判定は文字列 `/templates/` ではなく `filepath.Rel(engine, game)` が `templates/` で始まるか（Windows の `\`）。
- 既存 walk のエラー文が `name` を出している（`requires n` の持ち主は p）。統合の時に直す。
- stage-engine へ足した後、`go/internal/fetchengine` のテスト用の stageRules は「本物と同じ形」を名乗るが一覧の全部ではないので直さなくて良い。確かめは計画どおり bundle-zip の `unzip -l` 1 回で足りる。
- guide の登録: agents-pack/manifest.json に guide の行は無く、`agents-pack/guide/*.md` はフォルダで拾われる形（novel.md と同じ）。「実装の最初に確認」は消してよい。
- 見積り 7〜8 h は妥当。段 4 の「4 本を別々のゲームで 1 回ずつ＋重ねる 1 回」は java を回す担当 1 人の枠で順に。
