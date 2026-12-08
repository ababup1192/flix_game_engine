# release-gates-value 引き継ぎメモ（読むだけの調べ）
- 段①: 作った日（git log -S'<target>:' -- Makefile mk）
  release-guard 2026-07-19(453f229c1)/ sync 2026-05-12 / test-release 2026-11-19(a4776dc6c) / web-load-check 2026-11-27(ec5f6f6e8・web-size abab6dd6d・web-budget 60b5b2241)
  go-test-full 2026-11-26(ad5b081f3)・recall 床 2026-12-04(9c46bdb9d) / gl-parity 2026-08-11 頃 / determinism 2026-11-04(71a63c3a6) / physics2d-same 2026-11-26(a222b37bf)
  new-game-check 2026-11-19 の門化・release の門へ 2026-12-02(690b33a54) / gl-capture-check 2026-11-03(eb8d45dd1) / web-telemetry-check 2026-12-01(a3ca2c44c)
  tape-check 2026-12-05(ef58564f3) / smoke-devtools 2026-11-04(2f6f96b34) / webgpu-v1-check-web 2026-11-15(1a0aea3a8) / *-game-starter 2026-12-06(93c167a7f)
- 段③: release5.log 赤=webgpu-v1-check-web（中身は web-size +3.2%＝合わせただけ）、release6.log 赤=web-telemetry-check-game-starter（f600d7a67＝門の誤り）
- 段②の仕分けは下へ追記
- 段②の仕分け（commit 本文だけが根拠・下限）: 本物/合わせ/誤り
  release-guard 1/3/2（本物 871488679 追随の材料の commit 忘れ）/ sync 1/0/1（2f953da35 web 層の E7352）
  test-release 0/0/1（7f03f8647 混んだ機械）/ web-load-check(+web-size・budget) 1/4/2（d4629f40b DocSpec で wasm +1.9%）
  go-test-full 0/2/1（4d539ab2a 混むと tape が 10 分超え）/ recall 床 0/2/0（504c54faf・1d26c2b18）
  gl-parity 2/2/1 不明 1（5b06384b2 影の縞・e5af37b0c Xvfb カーソル落ち・f64d5a875 tsv が木を汚す）
  determinism 1/0/0（c18be8a28）/ physics2d-same 1/0/0（9bf71ea2f assets 無しの書き出し）
  new-game-check 0/1/1 / gl-capture-check 0/5/3 / web-telemetry-check 0/0/1（f600d7a67）/ tape-check 0/0/2
  smoke-devtools 0/0/0 / webgpu-v1-check-web 0/0/1（bd75863ee）/ *-game-starter は web-telemetry だけ誤り 1（同じ f600d7a67）
- 段③: release6 の OK の秒を使用。webgpu-v1-check-web-game-starter はどちらのログにも無い。
