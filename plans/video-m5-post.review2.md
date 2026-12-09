# video-m5-post レビュー 2

点数: **87 / 100**（review1 の重い指摘 1〜7 はすべて入った。このまま実装に入ってよい）

## 残りの指摘（軽い順ではなく重い順。どれも実装中に片付く程度）

1. `--cpu` のコマと静止画で「差ほぼ 0」が出るには、2 つの描き出しの設定がそろっている必要がある。FlowVideo の `cfg`（background を黒に上書き・scale=2）と、SceneRender（SHOT=ramp）の scale・background・generated の引き方（`sizeInfoOf` と `generatedTextureInfo`）を先に見比べ、違えば差の理由として書く。
2. 2 段目（FrameOf）へ進む目安が無い。例えば「1 コマの buildFrame が塗りの 1 割を超えたら」のように、数で決めておく。
3. `writeTapeWith` と `clipCode` の passes の型を `PassesOf[w]`（Option）にそろえると書いておく。そうすれば None の時の道が今の `writeFrames` と同じだと読める。
4. `start shot:ramp` の直後のコマは、tape.json の mark `ramp` の番号から引く、と書くと迷わない。
