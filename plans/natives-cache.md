# new-game が LWJGL の natives を毎回 Maven Central へ取りに行く件

## 何が起きているか（測った）

- `make new-game` は 35 秒の時点で、新しいゲームの最初の check に入った。そこで `lwjgl-*-natives-*.jar` 30 個を
  Maven Central から 1 本ずつ取りに行き、`lwjgl-sdl-3.4.1-natives-macos.jar` が取れずに止まった（2026-12-07）。
- **原因**: `go/internal/scaffold/scaffold.go` の `seedLib` が natives を写す元を `<engine>/render_gl/lib/external` に決め打ちしている。
  render_gl は engine_full の中（`engine_full/src/render_gl`）へ移ったので、`render_gl/lib/` はもう無い。glob は 0 件で、何も写らない。
  engine の作業コピーでは natives は `engine_full/lib/external` にそろっている（30 個）。
- natives は flix.toml の jar-dependencies（`url:`）で、coursier を通らない。だから共有の置き場
  `~/Library/Caches/flix_game_engine/mvn-cache`（`mvncache.Dir`、lib/cache の symlink 先）にも入らない。
- 配布物（bundle）は `@natives` を engine の根の `lib/external` に置くので、`seedLib` の `copyTree(<engine>/lib/external)` で写る。
  壊れているのは engine の作業コピーから作る時だけ。
- 残りの 33 秒は `engine-full-fresh`（engine_full・web の build-pkg、shader-bake の jar、fge-go を組む）。engine の中身が変わった直後だけかかる。
  2 回目は直した後に測る。この計画では触らない。

## 直し方

1. **mvncache に natives の置き場を足す**: `mvncache.NativesDir()` を足す。
   - 置き場: `FGE_NATIVES_CACHE` があればそれを使う。無ければ `<os.UserCacheDir>/flix_game_engine/natives`（mvn-cache の隣）。
   - `MVN_CACHE` には連動させない（あれは coursier の置き場の上書きで、意味が違う）。
2. **seedLib の natives の取り元を直す**。順番は次の通りで、先に見つかった物を使う（ゲームに既にある物は触らない。今の `Stat` で飛ばす形のまま）。
   1. `<engine>/engine_full/lib/external/lwjgl-*-natives-*.jar`
   2. `<engine>/render_gl/lib/external/…`（古い版の engine の作業コピー向け。無ければ 0 件）
   3. 共有の置き場 `NativesDir()/lwjgl-*-natives-*.jar`
   - Windows でも 3 を読む（symlink ではなくファイルを写すだけなので、開発者モードは要らない）。
3. **共有の置き場を埋める**: seedLib で 1・2 から写した jar を、置き場に無ければ置き場へも写す。
   - 一時ファイルへ写してから rename する（同時に 2 本作っても、途中のファイルを読ませない）。
   - 失敗しても止めない（1 行も出さない。置き場が無くても、今まで通り取りに行くだけ）。
   - これで、engine の作業コピーで 1 度作った機械では、配布物の engine や engine の外で作るゲームも置き場から引ける。
4. **fgeinstall.SeedCaches**: 配布物の engine の `lib/external/lwjgl-*-natives-*.jar` も置き場へ写す。
   既にある `mvncache.Seed` の隣に置き、同じく Windows 以外だけにはしない（3 と同じ理由で、ファイルを写すだけ）。
5. **文言**: 種付けの 1 行に、natives を何個写したか（どこから）を足す。0 個なら「初回ビルドで Maven Central へ取りに行く」と言う。
   stage-engine.json の `@natives` の why にある「render_gl/lib/external から」を、Makefile の bundle-zip の実際（render_gl と engine_full から集める）に合わせる。

## テスト（go/internal/scaffold・mvncache・fgeinstall）

- engine_full/lib/external にだけ natives がある engine から seedLib すると、ゲームの lib/external に全部そろう。
- engine 側に無く、共有の置き場にだけある時も、そこから写る（`FGE_NATIVES_CACHE` を t.TempDir に向ける）。
- engine から写した後、共有の置き場にも同じ名前の jar ができる。置き場に既にある物は書き換えない。
- ゲームに既にある jar は上書きしない。
- `NativesDir` は `FGE_NATIVES_CACHE` を優先する。

## 確かめ

- `go test ./internal/scaffold/ ./internal/mvncache/ ./internal/fgeinstall/`
- `make new-game GAME=<scratch> …` を 2 回流し、2 回目の時間と、ログに `Downloading … natives` が出ないことを見る。
- gates.json の go の表は新しいファイルを足さないので触らない。

## やらないこと

- 最初のビルドで Maven から取った natives を、後から置き場へ戻すこと（flix を起こす所に口が要り、広がる）。
- 置き場を `~/.flix_ge` へ移すこと（人が選ばなかった）。
- engine-full-fresh の 33 秒（別の題。2 回目の時間を測ってから決める）。
