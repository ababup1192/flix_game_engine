# render-item-exhaustive レビュー 2（第 2 版・2026-12-06・main 96e01501e）

対象: `plans/render-item-exhaustive.md`（第 2 版）・notes の「第 2 版」の節。読むだけ（コードは直していない）。

## 点: 84 / 100

review1 の M1〜M7 は、M5 を除いて直った。M5 は直す時に入れた K2 の取り出しが、名前の見え方（可視性）で一部の場所から呼べない（下の M1）。
段 0 の未確認 3 つは、どれも実装を止めない（下の「段 0 の未確認への答え」）。
見積もり 15〜16 h・数の門・`match-sites --check`・子の名前は妥当。

### review1 の必須が直ったか

| | 結果 |
|---|---|
| M1 役 `drawing` | 直った（第 6 節・第 9 節） |
| M2 expand-wildcard 29／28 | 直った。test は `--apply` の後に `git checkout` で戻す。src に絞る旗は段 0 でまとめて足す |
| M3 確かめ方 | 直った（共通の終わり 1〜6）。置き場の心配は要らなかった（下の 2） |
| M4 Clipped の腕を def ごとに | 直った（第 10 節）。K2 へ寄せた所の行は意味が無くなるので整理する（S2） |
| M5 K1／K2 | 分け方は良い。ただし K2 の取り出しが呼べない所がある → **新しい M1** |
| M6 寄せを外す | 直った（第 3.2 節・第 12 節） |
| M7 spike の答え | 直った |

## 必須の直し

**M1. 非 pub の `Render.asShader`・`asScene3d`・`asMultiMesh2d` は、Render の子でない mod からは呼べない。K2 の 17 のうち 7 が当たる。**
子のモジュールが親の非 pub を呼べるのは、`Render.Internal.*` が `Render` の子だから（MultiMeshItem・SpecFacts が `Render.leafOf` を呼べる理由）。
次の 7 つは Render の子ではない。

- App.Internal.AutoPreload.scenesOfItem・stripItem（役 app）
- App.Internal.FreeCamera3d.scenesOfItem・mapItem（役 app）
- PostStack.Internal.Passes.sceneIn・sceneInputsIn
- Annotate.named3d（役 app）

この 7 つで取り出しを使うには `Render` の pub が要る。そうすると第 9 節の「新しい pub を足さない」と第 3.1 節の「非 pub で足りる」が崩れ、engine の拡張として相談が要る。
加えて、この 6 か所（named3d を除く）は Clipped の再帰の腕を自分で持つ（`case Clipped(c) => scenesOfItem(c#inner)`）。取り出しへ寄せても、
`case Clipped(c) => … ／ case other => match asScene3d(other) …` という「Clipped か、それ以外か」の catch-all が残る。剥がす `leafOf`・`onLeaf` も非 pub なので、この 7 つからは使えない。

直し方の推し（新しい pub を足さない）:
- Render の子の中の K2 の 10（shaderSurfaces・withoutShaders・drawScenes3d の中・withoutScenes3d・SpecFacts の 3・MultiMeshItem の 2）は取り出しへ寄せる。
- 子の外の 7 は K1 と同じく**全腕を書く**（腕の中身は `=> Nil`・`=> None`・`=> item`・`=> hit` で、1 か所 5 行ほど）。種類を足せばここでも型が止める。
- **drawScenes3d の外側**の match（`case Clipped(_) => unwrapClip …`・`case _ => None`）は、unwrapClip の WhyNot（Clipped の時だけ呼ぶ・箱を作らない）があるので取り出しでは消えない。glyphFingerprint・drawShadersBy の外側と同じ S として表へ載せる。
- 数を直す: 寄せるのは 10、全腕は 28 + 7 = 35、表（残す）は 12 + 1 = 13。段 4 の後の N は 12 ではなく 13 の見込み。段 4 の見積もりを +0.5 h ほど。

## 段 0 の未確認への答え（どれも実装を止めない）

1. **`--max` の数え方**: `--catch-all` を付けると catch-all の数（test を含む）を、付けないと match の全部を数える。今日の値で、`--catch-all --max 122` は 0、`--max 121` は 1、`--max 133`（全部 134）は 1 で終わる。
   今のままでは数の門に test の 65 が入るので、計画どおり段 0 で src に絞る旗を足す必要がある（足せば止まらない）。
2. **fpkg-store の同時書き**: 心配は要らない。置き場は `<engine の根>/build/fpkg-store` で、`worktree-seed.sh` が worktree ごとに `build/fpkg-store` を clone する（main の置き場を書かないため、と WhyNot にある）。鍵（`build/.fpkg-store.lock`）も根ごとにある。
   ノイズの担当の worktree とは別の置き場なので混ざらない。条件は「worktree-seed を流してあること」だけ。段 0 (c) は「seed 済みか確かめる」1 行で足りる。
3. **reference-check の置き場**: テンプレ側の口。`mk/game.mk` の `reference-check: render-all`（テンプレの Makefile が game.mk を include する）。`cd templates/game-starter && make reference-check` で流れる。
   ただしこの口は**絵の値段（render-budget）も見る**ので、絵と関係ない理由で落ちうる。段 0 で「前から落ちる場面・前から落ちる値段」を両方控える。

## 任意

- **S1.** 共通の終わりは毎段 `sync-engine-full`（flix check と build-pkg）と、テンプレ 2 つの render-all を流す。段 2 の 2 コミットと段 3〜5 で 6 回ほど回る。java の担当は 2 本までなので、テンプレ 2 つの render-all を同時に流すと sync と重なって 3 本になる。順に流すと書く。
- **S2.** 第 10 節の「unwrapClip の後で当てる」の行には、K2 へ寄せて match が消える物（withoutShaders・withoutScenes3d・missingParamsWith・drawShadersBy の中・shaderSurfaces）が混ざっている。「全腕を書く所だけ」の表へ絞ると、段 3〜4 の担当が迷わない。
- **S3.** 取り出しの `asShader` などには、test で網羅を守る物が要らない（型が守る）。代わりに段 4 で「`Some` を作るのは当たった時だけ」を bench の割り当てで見る、で足りる（計画どおり）。
- **S4.** 数の門の N の予定（57 → 37 → 13）は、M1 を直した数に合わせて第 5 節の表と notes の両方を直す。

## 調べの記録

- refactor を引いた回数: show 6（--cached）・match-sites 3（`--max` の数え方を見るため）。
- .flix に grep は使っていない（Makefile・mk/game.mk・bin/fpkg-store.sh・bin/worktree-seed.sh だけ grep した）。
