# hook: make -p と starterRead の for ループ

## 段 1 調べる
- hook は hook-search-first（searchfirst.go）に集約。設定は bin/lint-rules/hooks.json（ゲームへ配られる元）。
- ① は新 hook を作らず RunSearchFirst の先頭に makePrintReason（makeprint.go）を足し、hooks.json に `makePrint`（message・engineNote）を置いた。
- starterRead の設定は出荷の hooks.json に無い（git grep で 0 件）。テストだけが足している。出荷へ入れるかは親の判断。

## 段 2 決めたこと
- ① 止める: `make` の -p / --print-data-base / 束ねた -sp。通す: -n・-q・--dry-run・--question・`-f /dev/null`・make 以外（mkdir -p）。
  ENGINE は local.mk、無ければ Makefile から。Makefile の値が `$(` を含む式なら場所の文は省く。cd・-C の先も見る。
- ② for ループ: loopReadTargets（starterread.go）。`for VAR in 語…` の語を、本文が cat・head・広い sed に当たる時だけ数える（$f を語に置き換えて既存の WholeCatTargets / BroadReadTargets に渡す）。
- 人の決定（途中で追加）: 「1 度止めたら通す」をやめた。雛形の丸ごと読みは何度でも止める。印（markInTranscript）は文言の出し分けだけ（2 回目以降は一覧なしの短い文言 starterRepeatMessage）。
  通す物は同じ: 1 本だけ・範囲指定・変更済み・minFiles/minLines 未満。

## テスト
- makeprint_test.go 16 本、starterread_test.go に for ループ 6 本＋2 回目の 3 本（旧「通す」を書き換え）。

## 残り
- 出荷の hooks.json に starterRead を入れるか（親）。
