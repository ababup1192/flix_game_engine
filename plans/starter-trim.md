# game-starter の見本を外す手数を減らす（小さな計画）

## 0. 何が起きたか
1 回目（swarm・手数 76）で、`fge new` の後に主人公・KeysDoc・SampleDoc を外して改名するのに 9 手（#23-24・#30-33・#71・#73）。
テンプレートを読むのに別に 5 手（#4・#15-17・#22）。消した Doc をテストが引いていてコンパイルエラーも増えた。
原因は「どれが見本で、どこから引かれているか」がテンプレートのどこにも書かれていないこと。外す作業そのものは機械的。

## 1. 9 手の中身と依存（templates/game-starter を読んで確認）
| 手 | 中身 |
|---|---|
| #23-24 | KeysDoc.flix・player.keys.json・keys.schema.json を消し、SampleDoc→FlockDoc と sample.*→flock.* を改名（rm の連鎖が 1 回目は効かず #24 で打ち直し） |
| #30 | Res.flix の Docs・Res の欄 `sample`/`keys` と `withSample`/`withKeys` |
| #31 | Controls.flix の `inputOf`（KeysDoc を読む）・`loadDocs`・`reloadSample`/`reloadKeys`・`docTable` の 2 行・冒頭コメント |
| #32 | Game.flix（担当の World が Res を要る形になったための直し。見本とは別の事情） |
| #33 | Shots.flix・SceneRender.flix の `initialWorld`（同上） |
| #71・#73 | AGENTS.local.md・README.md の主人公の説明を書き直す |

引く向き（これが書かれていない）:
- KeysDoc ← Res（Docs・Res・withKeys）・Controls（inputOf・loadDocs・reloadKeys・docTable）・TestRules.res()・TestDocs の 3 本・project.json の editor.resources(keys)・E2e の roles（コメント）
- SampleDoc ← Res・Controls（loadDocs・reloadSample・docTable）・World.moveHero（speed）・View.inputOf（**quitPrompt**。見本でない欄が混ざる）・DocSchemas・TestDocs の 2 本・TestRules・project.json(sample)
- 主人公 ← World（SessionRec・heroAt・heroBox・placeHero・moveHero）・View（halo・hero・In.hero）・Starts（at）・E2e（x・y の問い）・e2e/walk.flow・TestStarts 全部・TestRules の 4 本・sprite.json の hero・Res.shadeRamp

## 2. 案の比べ
| 案 | 次の担当の手数 | 守り続ける代金 | 骨組みの計画 | 変える量 |
|---|---|---|---|---|
| a 手順を 1 か所に書く（AGENTS.local.md） | 9→4〜5 | 文が古びる。実在の検査 1 本で防げる | ぶつからない | 小（文 25 行） |
| a+ a ＋ テストを 1 ファイルへ寄せる ＋ 案内 1 行 | 9→3〜4 | a と同じ ＋ 移したテストの保守は変わらず | ぶつからない | 小〜中（テストの移動のみ・画素差なし） |
| b 見本を src 1〜2 ファイルへ寄せる | 9→4（配線は残る） | 低い。World の x・y・Res の欄・docTable の行が元々必要で、寄せても消えない | World・Res を触るので §3 と衝突しやすい | 大 |
| c `fge new --bare`（印の区間を写す時に削る） | 1〜2 | 高い。10 ファイルに印・見本あり/なし 2 通りが組めることを門で守る・主人公なしの World | §5.4「1 つの旗に 1 つの意味」と別軸の旗になり衝突 | 大 |
| d 見本なしの別テンプレート | 1〜2 | 高い。TEMPLATE_DIRS・title.png・lint-palette・check-refs・agent-eval を 2 倍守る・写しがずれる | §5.1（テンプレートを減らす方針）と逆 | 大 |
| e 既定から見本を無くす | 2 | 中。KeysDoc は docs/modules/input.md の実例・walk.flow・title.png を作り直す | 骨組みの 2D の役を弱める | 大 |

## 3. おすすめ: a+
理由: 手数の元は「探して読む 5 手」と「消し残し→コンパイルエラー」で、どちらも**一覧と順序が書かれていれば**消える。
b は配線が残るので手数が減らず、c・d・e は常に 2 通りを守る代金が見合わない。骨組みの計画（§3・§5.4）に触れない。

## 4. 段・テスト・門
1. **手順の節**: `templates/game-starter/AGENTS.local.md` に「## 見本の部分（外したらこの節を消す）」を足す。
   §1 の依存を表にし、順は「テストを外す → src の使う側 → Doc とファイル → project.json → DocSchemas → README・AGENTS.local.md」。
   SampleDoc の quitPrompt は見本でないので、外すなら View.inputOf を直すと明記する。
2. **テストを寄せる**: TestDocs の sample・keys 5 本と TestRules の主人公 4 本を `test/TestSample.flix` へ移す（中身は変えない）。
   TestStarts は主人公だけなので丸ごと同じ扱いと節に書く。`res()` の 2 欄だけ残る所を節に書く。
3. **案内**: `fge new` の最後（`go/internal/scaffold/scaffold.go` の案内）に「見本を外す手順は AGENTS.local.md の『見本の部分』」を 1 行。
4. **実在の検査**: `scaffold_test.go` に、節の中のバッククォートのパスが templates/game-starter に在る検査を 1 本（文が古びるのを防ぐ）。
- 門: `go test ./go/internal/scaffold`・`make new-game-check`（産声の check→test→lint→render。テスト移動で壊れないこと）・`make lint ONLY=jargon`。
- 試し 1 本（捨て作業場・sonnet 1 人・節だけを頼りに外して改名）で手数を数える。合格は 4 手以内・コンパイルエラーの直しが 0〜1 回。

## 5. 人に決めてほしい事（おすすめ付き）
1. a+ で進める（おすすめ）か、c を骨組みの計画の後に回して検討するか。
2. SampleDoc の名前と quitPrompt: 今回は触らず節に注意だけ書く（おすすめ。名前の整理は DocSpec・骨組みの計画と一緒）。
3. 試し 1 本（約 $0.5）を流す（おすすめ）。

## 6. やらない事
- `--bare`・別テンプレート・見本の削除（c・d・e）。
- World・Res・View の構造を寄せ直す（b）。
- 外す作業を自動で行う道具。Studio・reference の絵・check-docs-sync の変更（a+ は触れない）。
