# S3-P1a 引き継ぎメモ

- ① 今の形: 各検査の本文が precommit.runLint・runMake・runProjectSteps から os.Stdout へその場で流れ、止めた物は 17 行の中に埋もれていた（ゲームで pub-no-caller 1 件を作って確認）。
- ② 実装: go/internal/precommit/report.go（settle で止めた物と止めなかった物へ振り分け・build/precommit.log・規則ごとの件数・--json）。判定（終了コード）は触らない。jargon の warn と flixlint facts は止めた時も log へ。
- ③ 比べ: 止まる例（pub-no-caller・jargon）と通る例で、旧 fge-go と新 fge-go の終了コードが一致（1・1・0）。止めた本文は塊に全部ある。実走（B）は未。
