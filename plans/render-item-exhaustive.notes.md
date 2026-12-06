# render-item-exhaustive 引き継ぎメモ（調べの段・2026-12-06）

計画: plans/render-item-exhaustive.md

## 結論
- match-sites Render.Item: 134（37 ファイル・src 67・test 67）・catch-all 122・網羅 12。元の 131/119 から増えた。
- src の catch-all 57 = M 修飾 17・G 向き・置き場 3・K 問い合わせ 24・S Clipped 判定 8・F 速い道（Extract）5。腕を全部書く 44・残す 13。
- test 65 は取り出し（Some/None）で残す。
- engine_tools・render_gl・engine・Main に match 0。テンプレートは sound-novel-starter だけ多い（10 ファイル・約 45 行・test が中心）・retro3d は組み立てだけ。
- 先に分けないと（Render.flix 1200 行ちょうど）腕を書いた時に上限を超える → 段の順は「分ける→腕を書く→lint」。
- zMapped 3 重複・scenesOfItem 3 重複を見つけた（寄せ先は人に聞く）。
- lint: match-sites が catch-all を数えられる。凍結の前例は `bin/fge layers freeze`・max-lines の exempt。forbid（正規表現）は enum の型を知らず使えない。

## 未確認（実装の段 0 の spike で）
- 子のモジュールが親（Render）の非 pub の def（leafOf・onLeaf・unwrapClip・styleOf）を呼べるか（Flix の可視性。MultiMeshItem は今 `Render.leafOf`・`Render.unwrapClip` を呼んでいるので呼べる見込み）。
- Flix に or-pattern があるか（無い前提で書いた）。
- `expand-wildcard` の `--skip` を何度も付けられる・長い list を渡せるか。
- 根の src の新しい子のリンクの足し方（前例 84bee35ad）・layers add で `app` に入るか。
- scanItem が Poly・Scene3d を数えない理由。
- bench 4 ファイル（gl_parity・webgpu_v1・web_engine_compare）に match があるか（組み立てだけと推定）。engine_full は索引が作れず grep で 1 ファイル。
- 描き出しの SHA の取り方（`make render-all` の出力先）は実装の担当が段 0 で確かめる。
- ScreenPassKind などの数は今日の match-sites（9/13/10）。

## 作業ログ
- refactor を引いた回数: match-sites 5（Render.Item 2＋他 enum 3）・show 5・outline 1・usages 3（うち 1 回は bench 全部の索引づくりが走ってしまい重かった。以後 usages は engine の根で使わず）・search 2。
- .flix に grep を使った所: ① templates/*・src/render_gl・engine_tools・engine・bench の `Render.Item` と `Item.<case>` の数（テンプレートは索引が作れない: game-starter が `DocSpec.colorOf`、game-starter-3d が `DocField.keyList` の名前解決で止まる。ほかのパッケージの数は match-sites が engine_world だけに出したので、他にも無いことを grep で裏取り）② `sed -n` で Extract.flix の数か所を読んだ（pushPlain など match-sites の位置から 10〜30 行）。この 2 つだけ。

## 人の決め（12-06）
- 計画の第 11 節「決めてほしいこと」8 つは、すべて推しどおりで了承（「いいよ」）。順序は直し→lint・lint は作る・速さが 3% 以上落ちた所だけ「残す」へ・重複は別コミットで寄せる・scanItem は数えないと明示・test は残す・sound-novel は触らない・子の名前は PassPlan・Modify・Inspect。
- ただしレビュー（review1）で推しが覆った項目は、人へ聞き直す。

## 第 2 版（レビュー review1・72 点を受けて）
- 直した必須: M1 役は `drawing`（layers cover・check を段 1 の終わりに）／ M2 expand-wildcard は 29 書ける・28 手（M17 は全部手）・test は `--apply` 後に `git checkout -- engine_world/test`（src 絞りの旗は段 0 でまとめて足す推し）／ M3 確かめは毎段 sync-root-src-missing・sync-engine-full・reference-check（補助 baseline-check）・engine_full/src の symlink も git add／ M4 Clipped の腕を def ごとの表（第 10 節）／ M5 K を K1（8・全腕）と K2（17・非 pub の asShader・asScene3d・asMultiMesh2d へ寄せる）に分け、F は 4／ M6 重複の寄せは外して別の計画（同じ役の中だけ、または Render の新しい pub は人に相談）／ M7 spike の答えを書き戻し（親の非 pub は呼べる・or-pattern 無し・scanItem は意図どおり）。
- 入れた任意: S1（段 0 の数の門）・S2（match-sites --check・キーは Mod.def・理由が空なら読み込みで止める）・S3・S4（Modifiers・Inspect・PassPlanning）・S5・S6・S7・S8・S9。入れなかった物は無し（全部入れた）。
- 見積もり: 段 0 1.5・段 1 1.5・段 2 3・段 3 3・段 4 4.5・段 5 0.5 → 13〜14 h・lint 2 h を足して 15〜16 h。
- 人に聞く事: 増えていない。軽い確認が 1 つ（子の名前を承認済みの Modify・PassPlan から Modifiers・PassPlanning へ変えた）。人に相談（別の計画）: 重複の寄せで Render に新しい pub を足すか。
- 未確認（段 0）: `--skip` の使い方・`--max` の数え方（catch-all の数か）・bench 4 ファイルの match・bench の揺れの幅・fpkg-store の同時書き・reference-check がテンプレごとの口か（Makefile の頭には見つからず、テンプレ側の口の可能性）。

## 段 0〜2 実装（12-06・枝 worktree-agent-adb37344c474ef88d）
- コミット: 642fff192（段 0 数の門）・f18ee721f（PassPlanning）・de0928b61（Modifiers）・2d24b19f2（Inspect）。計画本文は review2 M1 を取り込み済み（寄せる 10・全腕 35・表 13・段 4 の後 N=13）。
- 数の門: match-sites は flixlint（外の Go module v0.10.0）の中で engine から旗を足せない。engine 側に `bin/fge enum-catch-all`（go/cmd_enumcatchall.go・設定 bin/lint-rules/enum-catch-all.json の maxSrc）を足し、`match-sites --catch-all --json` の sites から test パスを除いて数える。precommit.json（engine 4 パッケージの src の .flix）と `make lint ONLY=enum-catch-all` に登録。今の値 57。段 3 の後は maxSrc を 37 へ。
- 行数: Render 1200→915・PassPlanning 50・Modifiers 217・Inspect 141（doc は Render に残すので子は薄い）。
- 新しい pub は足さない決め: withParamsItem・snapVec・multiMeshCountsOf は Render の残りや他の子が呼ぶ非 pub なので動かさず Render に残した（段 3 以降で腕を書く時もここは Render）。
- templates の reference-check は engine を fpkg 越しに引くので `make sync-engine-full` が先に要る（飛ばすと Undefined name で落ちる）。game-starter は段 0 の前から 4 枚（main・quit・title・walk）NG（予算の検査まで届かない）。game-starter-3d は 5 枚 OK・予算 OK。各段の後も画素（SHA）が前と同じ。
- bench sprite-stress-bench を 3 回: n=5000 の frame_p50 2.99/2.43/2.45・n=10000 の p50 6.71/5.23/5.32（1 回目だけ約 20% 重い・2〜3 回目の幅は 1〜2%）。
- 移す道具: scratchpad の move.py（def 名の一覧から子へ移し、Render に doc＋署名＋1 行の転送を残す）。非 pub を外から呼ぶ所があると pub を足す必要が出るので、その def は動かさない。
- 作業環境の注: worktree 内の auto mode は pub を足す編集（snapVec の pub 化）を止めた。計画の「新しい pub を足さない」と同じ向きなので従った。

## 段 3〜5 実装（12-06・枝 worktree-agent-a8d06689d7e9fef03）
- 土台: 枝は段 0〜2 の merge（4d403defd）より前にいたので、最初に main へ fast-forward した。
- コミット: c51eb6d8c（段 3）・d49c275f8（段 4）・段 5（WhyNot 13 か所と enum-catch-all.json の allowed 表）。
- 数: 57 → 36（段 3）→ 13（段 4・上限 13）。段 3 の時点で multiMeshCountsOf も全腕にしたので計画の 37 でなく 36。
- Light.tintHalo は match を消して `Render.fade(light#halo, Render.tinted(light#color, item))` にした（Sprite に対して同じ結果・新しい pub なし）。
- Render に非 pub の asShader・asScene3d・asMultiMesh2d（全腕・Clipped は bug!）と atCenter 用の非 pub `centered`。asShader の戻りは record 型を直に書いた。
- bench sprite-stress-bench（n=10000 の frame_p50）: 前 5.30/5.10/5.12・後 5.17/5.13/5.23。n=5000: 前 2.46/2.43/3.07・後 2.44/2.46/2.59。差は 1% 以内。この bench は Shader・Scene3d の経路をあまり通らないので、withoutShaders などの割り当ては見えていない（残す所は無し）。
- game-starter の main・quit・title・walk は段の前後で SHA 同じ（NG のまま）・game-starter-3d は 5 枚 OK・予算 OK。
- 道具の注: worktree 内の Bash は git と同じ行にある長い heredoc を「複雑」と止める。python は scratchpad のファイルへ書いてから流す。

## 段 6 実装（12-07・枝 worktree-agent-a31c3c38e360222aa）
- 表を強制: enum-catch-all.json の `allowed`（キーは Mod.def・count 省略は 1）を Go が読む。表に無い def・count 超え・表の行より減った/消えたで止まる。理由が空・enum が設定に無い・def 重複・count 負は読み込みで止まる。
- maxSrc はやめて表の合計が上限（二重管理を避ける）。
- 索引: match-sites は refactor の Builder.Load がソースの中身のハッシュで索引を持ち、古ければ自分で作り直す（黙って古い索引では通らない）。layers の StaleIndex は decl.tsv のファイル別ハッシュを見る別の道。順番は precommit.json で layers の後ろへ移し、作り直しを 1 回で共有。
- gates.json の go の表に go/cmd_enumcatchall が無く precommit が落ちたので足した（段 0 の取りこぼし）。docs/api-digest も main 側のずれで再生成。
- 試し: 子へ `case _` 追加→止まる・表から 1 行消す→止まる・precommit（layers→enum-catch-all の順）で止まる。すべて元へ戻した。
- 別の enum を足す手順は docs/engine-verify.md「enum の match の「その他」の腕」。

## 印へ替える（12-07・枝 worktree-agent-a64814fa1d2edc721）
- 許す所の表（JSON の `allowed`）をやめ、catch-all の腕の行か直前の行の `// catch-all-ok: 理由` にした。13 か所の WhyNot の文をそのまま印へ替えた（二重に書かない）。
- lint（go/cmd_enumcatchall.go）: match-sites の site（match の範囲）から、最初の腕と同じ字下げの `case _`・`case 変数` の腕を拾う（入れ子の match の `case _` は見ない）。印なし・理由が空・古い印（どの catch-all にも使われなかった印）で止まる。`--list` で許している所の一覧。
- 落とし穴: engine_world は src/engine_world・engine_world/src・engine_full/src/engine_world の 3 つの名前で同じ実体が見える（symlink）。match-sites のパスも走査のパスも EvalSymlinks でそろえる（そろえないと同じ印が 3 回「古い」と出た）。実体は engine_world/src。
- 試し: 印を 1 つ消す→止まる・Modifiers に印なし `case _`→止まる・全腕の match に印→古い印で止まる（どれも戻した）。
- 土台: 枝が古かったので最初に main へ fast-forward した。go の precommit の並び順の test（TestChecksRunInRulesOrder）と testselect の test は main からすでに赤（この変更と無関係）。
