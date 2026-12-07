# plugin-samples 第 2 レビュー（opus・2026-12-07）

対象: plans/plugin-samples.md（第 2 版）。読むだけ。今回は計画の字だけを照らした（refactor は第 1 レビューで引いた分を使い、新たには引いていない）。.flix に grep は 0 回。

## 点数: 84 点（80 点以上。ただし下の「人の指示を門に入れる」は実装前に直す）

## 1. review1 の必ず直す 5 点
| # | 指摘 | 判定 | 見た所 |
|---|---|---|---|
| 1 | pub-no-caller と丸ごと写す形 | 直った | §1 の注意・§6 の S3a（0.5 h）・§8 の問い 1（S3a の結果次第で出す） |
| 2 | plugin.json の `files` | 直った | §2.1〜§2.4 は 6 欄・§4 の 2 で置き場の決まりから写す |
| 3 | テストはゲームの Mod を引かず 1 個で緑 | 直った | §1・§6 の合格線 3（一時コピーで 1 個ずつ） |
| 4 | 升の型・push の戻り | 直った | §2.1 で pub は `Grid.Cell`・`push` は `Option[{ from, to }]` を返す・§2.2 も Cell |
| 5 | §8 の 2 問・guide の行 | 直った | §0 の決定済み・§4 の最後で guide に足さず README に「手で写す」 |

任意の点（合格線を flow に・作る間の元はゲーム 1 つ・S5 の頭で plugins/ の拾いを確認・画風は担当が決める・画素の行の書き直し・vitals の理由 2 点・Settings の単位と dt の上限・口を持たない Plugin）も全部入った。

## 2. 人の新しい指示（engine の拡張が要る物は作る前に相談）が段の門に入っているか
- **入っていない**。今あるのは §7「やらない事」の「足りないと分かったら止めて人へ出す」の 1 行だけで、§6 の段の表・合格線・作る担当への依頼文の 3 つのどれにも無い。担当は段の表と依頼文を読んで動くので、ここに無いと拾われない。
- 直す（実装前に・必須）:
  1. §6 の S3・S4 の行に「**各 Plugin を書く前に、使う engine の口が §1 の表の pub だけで足りるかを見る。engine/・engine_world など engine 側の pub の追加・変更が要ると分かったら、その Plugin で止めて人へ相談する（作らずに報告）。他の Plugin は続けてよい**」を足す。
  2. 合格線に「engine の差分は `plugins/` と README だけ（engine/・engine_world の .flix の差分 0）」を 1 行足す（S5 の後に `git diff --stat` で見る）。
  3. 作る担当への依頼文の 3 つに、上の止まる条件を書くと明記する。
  4. §8 の問い 1 の「`src/Plugin/**` を外す」の先がどこかを書く。lint の表が game-starter（テンプレート）の物なら engine の拡張ではないが、`pub-no-caller` が engine 側（go の lint・engine の flixlint）にあるなら**engine の拡張に当たるので、この指示の相談の対象**になる。S3a で「規則がどこにあるか」も記録させる。

## 3. 残る小さな点（任意）
- §4 の 3「project.schema.json の `additionalProperties` の有無は段 3 の最初に見る」は古い。game-starter の project.schema.json は Studio の sections の形で、JSON Schema の `additionalProperties` を持たない（第 1 レビューで確かめた）。「schema は未知の欄で止めない形。`plugins` を書いて `bin/fge check` が通るかを S3a で見る」に替える。
- §9 の「templates の refactor は java が要る」は当たらない。game-starter には索引があり、`../../bin/fge refactor outline --cached src/World.flix` が java なしで引ける。次の担当への案内として書き換える。
- §2.1 の push は中で `TileState` の tuple に変えて持つとあるが、pub が `Set[Grid.Cell]` なので、`TileState` を使わなくても書ける。使う engine の欄から外してよい（どちらでも可）。
