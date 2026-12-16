# ASTから走査の候補を探し、WASMの実測と照合する

```sh
bin/fge refactor complexity Render.Internal.PassReads.passReadNames
bin/fge refactor complexity Render3d.SceneList --depth 2 --limit 20 --json
bin/fge refactor complexity --all --self --profile build/crest17/final.cpuprofile --names build/crest17/final/classes.names --report build/crest17/final.json
```

resolved AST の ApplyDef とラムダから、操作ごとに最悪時の走査量を表示する。n1 はその操作の一番外側の入力長、n2 は内側の最大入力長。別の行の n1 は同じサイズとは限らない。比較や要素処理を定数と仮定する。range は生成長を使う。flatMap の出力コピーは含まない。分岐は全候補を列挙する。関数全体の上界や実行回数は求めていない。

passReadNames では items の中の billboard 走査に対して O(n1 × n2)、その後の List.distinct に対して収集した名前の数の二乗が別に出る。前者は実際には各アイテムの billboard 数の合計に依存する。重複排除の入力が小さければ二乗でも軽い。

名前指定で既定1段、--all で0段、最大3段まで関数を展開する。unknown は未対応の呼び出し、展開範囲外など。リストの残りを同じ引数に渡す単一の直接再帰は、呼び出しの連鎖を最大 O(n) と推定する。それ以外の再帰の深さや動的呼び出し、任意の高階関数、ローカル関数の本体は推定しない。解析は1定義2万ノード、展開512件で打ち切りを表示する。通常は10関数、各6件まで。--json は --limit 内の全操作を出す。静的な並びは入れ子の深さと二乗操作を優先する目安。

CPU 計測を渡すと 既定で selfMs 降順、--inclusive で inclusiveMs 降順。Chrome CPU profile の次の標本までの時間を web-perf の cpuFrames で割る。再帰と @caller は同名を一度だけ数える。親子の inclusiveMs は重なる。Time が null なら未観測。インライン化や標本数の影響もある。同じビルドの classes.names と同じ走行の --out を使い、ソースの revision も別途照合する。時間の一致だけでは同一性を証明できない。

保存済み crest17/final では passReadNames が呼び出し先込み約0.0152 ms/frame、putMaterialRow が約0.0651 ms/frame。現在のソースとの対応は名前による。改善の判定には同じコースで入力サイズを変え、実際の反復数と時間の変化を確認する。

## 優先順位と変更の確認

Priority は1から始まる。観測済みの関数を先に出す。CPU 時間が同じ場合や未計測の場合は、カウンタありを先にして反復総数、走査の入れ子の深さ（二乗は1段加算）、反復内の生成候補数、入れ子の走査候補数、関数名で比較する。反復数は同じ計測区間で集める。静的順位は入力分布を含まず、削減できる時間を保証しない。Facts は直接の操作だけを数え、展開した子の分は含めない。Collections は新しいコレクションを返し得る操作の箇所数で、実際のヒープ割り当て数やバイト数は不明。

基準の Git checkout で同じバージョンのツールを使って1行目を実行し、変更後に2行目を実行する。Revision は HEAD の記録だけで、未コミットの変更も解析に含む。リネームした関数は新規扱い。

```sh
bin/fge refactor complexity --all --snapshot > /tmp/before.json
bin/fge refactor complexity --all --baseline /tmp/before.json --lint
```

--baseline は直接の二乗走査、反復内走査、反復内生成のいずれかの候補数が増えた関数に絞る。--lint は候補増加で終了コード1、増加なしで0。通常の check には影響しない。--profile 等の3ファイルも渡せば変更箇所を実測順に並べられる。

JVM の計測用ビルドだけに tools/complexity/LoopCounts.java を含める。調べるループの入口で入力長を記録し、早期終了を含む各呼び出しの終了時に LoopCounts.record(完全修飾名, 入力長, 実行した反復数) を1回呼ぶ。区間末に LoopCounts.drain() の戻り値をファイルへ書いて --counts FILE で渡す。形式は {"Module.def":{"Calls":2,"Input":12,"Iterations":10}}。計測の負荷があるので時間は別の走行で取る。WASM に自動挿入はしない。
