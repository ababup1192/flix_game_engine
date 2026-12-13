# macOS arm64 の Dawn 7458

jWebGPU 0.3.4 の [Dawn 7458](https://github.com/xpenatan/jWebGPU/blob/0.3.4/gradle/libs.versions.toml) に、上流の [表示の競合修正](https://dawn.googlesource.com/dawn/+/6c89318c3ca666e54bda3c012e9e2c4967ec4fff) と [描画先取得のタイムアウト処理](https://github.com/google/dawn/commit/5f9fb000bd25dcef16ced3312c8c8d06218a06dc) を移植した。
Dawn は同じ Metal queue に表示を予約してから送信する。描画先が取れなければ TIMEOUT を返し、Java 側は texture を参照しない。

## ローカルで組む

Apple Silicon Mac、Xcode Command Line Tools、JDK 25、Python 3、CMake、Ninja、Git が必要。
リポジトリ直下から実行する。ソースと依存の取得にネットワークを使う。C++ は最大 2 並列。

```sh
bash render_gl/native/dawn/build.sh
make gl-jar
bash render_gl/native/dawn/check.sh
```

- build.sh は新しい作業ディレクトリでバージョンとコミットを確認し、Dawn と JNI をビルドする。package.sh は署名、JNI のシンボル一覧、表示処理の呼び出し順を検査して `build/dawn/fge-dawn-0.3.4-metal1.jar` を作る。
- make gl-jar は修正版があれば GL jar と一緒に各プロジェクトの lib/external に置く。既に書き出したゲームの jar は変わらない。外部のゲームで使う場合は最新の FGE の GL jar と修正版 jar を両方 classpath に入れる。
- check.sh はローカルの Maven キャッシュにある通常版との同居を検査する。GPU デバイスもウィンドウも作らない。実際の描画やフリーズの再現テストは含まない。

## 配布版との違い

修正版はローカルの SDK 向け。公開 GL jar や Maven の配布物は置き換えない。修正版の resource とキャッシュには `metal1` を付け、classpath の順序で通常版に戻るのを防ぐ。

修正版がない場合、Mac のウィンドウ表示時に限り、配布版の直接 present より前に同じ Metal queue に送ったコピーの完了を待つ。
[Dawn 7458 の Metal 実装](https://dawn.googlesource.com/dawn/+/d952ec49e3d4b719c7196cfcb7d2a25b6c8b070d/src/dawn/native/metal/QueueMTL.mm#160) に依存する暫定対策で、並列性が下がる。標準 WebGPU の mapAsync にキュー全体の完了保証はない。配布版の native 内の nextDrawable の null 処理はこの待機では直せない。

上流の両修正を含む jWebGPU 配布版へ更新したら、ローカル jar の優先処理、表示前の待機、ビルド手順を一緒に外す。
