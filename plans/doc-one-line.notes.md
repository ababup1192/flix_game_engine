# doc-one-line 引き継ぎメモ

## 段 1 調べる（済）
- 2D・3D とも Doc 1 つで Res.Docs・Res.Res・Res.build・Res.with*・Controls.loadDocs・Controls.docTable・DocSchemas.files の 7 か所 + test/TestRules.res() の Docs の直書き（8 か所目）+ project.json の editor.resources。読み込み（loadShader など）が loadDocs と docTable に 2 回書かれ、食い違いうる。
- 型で分かれる理由: Docs は「読む（Fs.FileRead）」と「組む（純粋・アトラスなど導出の欄）」を分けるため。DocTable.Entry は With[Res, World] の上で閉じた関数なので、行から Res だけの読み込みを取り出せず loadDocs を表から作れない。DocSpec.file は型を Object へ消した FileCheck なので異なる Doc を 1 つの List に並べられる（行の closure で同じことができる）。
- rpg-starter は DocSpec を使わず手書きの loader・settle が行ごと・Map[SheetId, …]・MapDoc.loadTable(items) の Doc どうしの依存・同じ docId の複数行。hd2d は loadDocs が Result（落とす）・settle は World.settle を全行に。engine は 0.127.0 の package として取り込まれる（口を足すとリリースと版上げが要る）。

## 段 2 計画（済）
- plans/doc-one-line.md に案 A（Asset と表から schema）・案 B（Res だけの行の表から読み込み・読み直し・schema を作る。推し）・案 C（Go の codegen）。
- 推しは B: 足す所は Doc の宣言 + Res の 3 行（欄・既定値・行）。C は B の口の上に後から載せられる、と比べた。
- 未確定: Flix で同じ mod を 2 ファイルに分けられるか（C の分け方に効く）・起動時のアトラスの生成し直し回数・settleOn の id 打ち間違いの止め方。

## 段 3 レビュー 1（済・plans/doc-one-line.review1.md・72 点）
- 必ず直す: engine 無変更の B0（テンプレ内の表）と比べる・`DocSpec.Asset` は engine の asset（テクスチャ・音）と重なるので改名・loadAll が ReloadOn の行を読むか決める・口は最小（settleOn/mapEntry/unnamed は後）・pub-no-caller で外れる pub と文書の漏れ（startup・shader-doc・flix-conventions・quality-assurance・doc-design）を足す。
- アトラスの生成し直しは見立てより軽い（defaults と theme 行は空の sprites で生成するので重いのは sprite 行の 1 回だけ。行の順に依るので注記する）。型（w が戻り値だけ・closure で d を閉じる・層 app→framework）は書ける見込み。subeffecting は spike で。

## 段 2' レビュー 1（72 点）を受けた直し（済）
- 案 B0（engine を直さず、テンプレの src/doc/DocRow.flix の約 35 行に表を置く）を足して推しを B0 に替えた。B へ上げる条件は「別の家族のテンプレか外のゲームが写したくなった時」か「2D と 3D が食い違い始めた時」。Asset は DocFile へ改名した。loadAll は全行を順に 1 回ずつ読むと決め、ReloadOn は関数でなく欄で持つ。
- 口は最小にした（settleOn・mapEntry・unnamed・defaultsOf は入れない）。make-private の段と pub-no-caller の候補・漏れていた文書 7 つを足し、覚える口の数を数え直した。アトラスは問いから外して行の順の注記にした。人への問いは 3 つ（B0 か B か・名前・口を最小にするか）。

## 段 3' 第 2 レビュー（済・plans/doc-one-line.review2.md）
- 第 2 レビュー: 84 点・必ず直す 3 点（段 0 で索引から書き換える所と make-private の候補を引き直す・loadOr の後処理は wrap へ／2D・3D の DocRow.flix をそろえる検査と観測できる上げ条件／DocFile の形を 1 つに決め B へ上げる対応表を正す）。テンプレの refactor 索引が壊れていて（古い src/ThemeDoc.flix）テンプレ側は実物で確かめていない。

## 段 2'' レビュー 2（84 点）を受けた直し（済）
- 段 0 は usages が --cached を受けず java を起こすので、テンプレの build/refactor/spans-resolved.refs.tsv を直に読んで引いた。Shots・Starts に Docs・build は無く、withSprites（TestHero）・PlacesDoc.load/path（TestStarts）は pub のまま。DocFile・DocRow は B0 でも閉じた型にして、B と同じ名前・同じ形にした。2D・3D の DocRow.flix をバイトで比べる検査と、観測できる上げる条件 3 つを足した。docTableOf は toDocTable、schemaFiles は fileChecks に改名した。人への問いは B0 か B かの 1 つ。

## 段 4 実装・確かめ・コミット（済）
- 2D・3D に src/doc/DocRow.flix（バイト同一）・Res.docRows・DocRow テスト 3 本（2D）・Makefile の lint docrow-copy・文書 10 本を直した。check・test・flixlint・reference-check（2D 4 枚・3D 5 枚）画素差 0。3D の TestHero の test-calc は前からある。
