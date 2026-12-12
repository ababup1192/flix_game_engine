# ポストエフェクトの API 移行

## 設定を読む

個別の getter 17 関数を `PostStack.fieldsOf(stack)` に統一した。Stack の中の設定をそのまま返す。変更するときは従来どおり Stack に `PostStack.with*` を適用する。Fields から Stack を直接作ることはできない。

| 変更前 | 変更後 |
|---|---|
| `PostStack.bloomOf(stack)` | `PostStack.fieldsOf(stack)#bloom` |
| `PostStack.isFxaa(stack)` | `PostStack.fieldsOf(stack)#fxaa` |
| `PostStack.timeOf(stack)` | `PostStack.fieldsOf(stack)#time`（秒） |
| `Option.flatMap(PostStack.bloomOf)` | `Option.flatMap(s -> PostStack.fieldsOf(s)#bloom)` |

残りも `Of` を外したフィールド名で読める。対象は `exposure`、`viewTransform`、`colorGrade`、`vignette`、`depthOfField`、`quality`、`msaa`、`debugView`、`custom`、`background`、`distortion`、`heightFog`、`crt`、`ambientOcclusion`。型は変わらない。既存の `temporal` と `customParams` も Fields から読める。

旧名での検索例は `bin/fge api PostStack.bloomOf`。全項目の型は `bin/fge api PostStack.Fields`。外部のゲームで旧関数を使っていた場合は、エンジン更新時に呼び出しを置き換える。

## 描画処理の登録

基本は `App.withPostStackParams` に読み込み済みの Stack とフレームごとの値を渡す。固定の Stack は変更せず、時刻や露出だけを渡すことで描画手順を再利用できる。[霧や陽炎の例](../docs/scene3d.md) を参照。

既存の `App.withPostStack` と画面サイズ別の `App.withPostStackParamsFor` は同じ内部処理を使う。内部の `App.Internal.Paint.applyPostStack` と `applyPostStackParams` は削除した。ゲームからは App の登録関数を使う。

## 起動引数

`App.loadArgs` は非公開になった。開始地点を構築する場合は `App.buildStart` または `App.buildStartOn` に引数を渡すと、従来どおり `@パス` が解決される。ファイルの展開だけを行う公開関数はない。Web 起動に必要な `App.launchWithDevTools` は残した。

## 確認範囲

エンジンの参照、ベンチマーク、ガイドと Web 版のソースを確認した。外部ゲームは対象外。`bench/sprite_stress` は既存の `Num.cos` などの解決エラーで全体の索引を作れなかった。
