
## レビュー 1（opus・2026-12-07）62 点
- 必須: 写す名前を glob でなく ef.Toml の [jar-dependencies] の名前に絞る（古い版の natives が engine_full/lib/external・置き場から混ざる／fge-gl-*.jar が抜ける）。
- 必須: 置き場の場所は Deps に差し替え口で持たせ、既存テストが本物の ~/Library/Caches を汚さないようにする。置き場へ入れる前と置き場から使う前に zip として開けるかを見る（壊れた jar は Flix が取り直さない）。
- 必須: 原因の書き方を直す（render_gl は今もパッケージで、lib/ は gitignore・作らないだけ）。engine-full-fresh が seedLib より前に engine_full/lib/external を埋めるなら、置き場（手順 1・3・4）は無しで「取り元を engine_full へ替える＋名前で絞る」だけの小さい案を先に比べる。
- 2026-12-07 親: 小さい案（取り元を engine_full/lib/external・toml の [jar-dependencies] の名前だけ・大きさ 0 は写さない）で 88e86e056。new-game は 35 秒で止まる → 28〜31 秒で通る・natives の取りに行きは 0。共有の置き場（NativesDir）は効く場面が見当たらず保留（人へ報告）。
