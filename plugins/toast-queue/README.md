# toast-queue

ゲームの画面に出す知らせの列。`Annotate.showToast`（エンジンの開発用）とは別です。通知・notification・snackbar。

## 導入

ゲームのルートで実行します。

```sh
bin/fge plugin add toast-queue --example
```

- 依存プラグイン　なし
- 使用スコープ　core
- [例](example.flix) · [テスト](test/)

[例](example.flix)は拾った物の知らせの画面です。engine 0.152.0 以降（`Ui` が必要）で、`App.loadAndLaunch(() -> ToastQueueExample.app())` で開けます。

## API

`ToastQueue.empty(name)` を World の欄に持ちます（見えるのは 3 件・1 件は 3 秒。`withVisible`・`withSeconds` で変える）。`push(now, toast(key, payload), q)` で足し、`view(now, q, item)` か `entries(now, q)` で描きます。毎コマ呼ぶ口はありません。

- 同じ key は 1 件にまとめ、数を足して寿命を数え直します。
- 上限を超える時は、`withSticky` でない一番古い物と入れ替えます。
- `withSticky` の知らせは `dismiss(id, q)` か `clear(q)` まで消えません。押せるボタンを持つ知らせは `Ui.card` に付け、`Ui.blockPointer` でクリックが奥のゲームへ抜けないようにします。
- 音は `withSound(name)` を付け、`App.withAudio` の中で `cuesOf({ before = ws#before#toasts, after = ws#after#toasts })` を返します。

## ほかの使い方

同じ部品で、置き方と中身だけ変えます。消えない 4 件を右上に積み、押して開くか閉じる形（戦略）:

```flix
// 列は ToastQueue.empty("news") |> ToastQueue.withVisible(4)
ToastQueue.push(Clock.nowOf(w#clock), ToastQueue.toast(n#id, n) |> ToastQueue.withSticky, w#news)   // 足す
ToastQueue.dismiss(id, w#news)                                                                      // 閉じる
ToastQueue.view(Clock.nowOf(w#clock), w#news, e -> Ui.card("news", Ui.column(
    Ui.text(Ui.Role.Heading, e#payload#title) ::
    Ui.button("開く", Msg.Open(e#payload#id)) :: Ui.button("閉じる", Msg.Close(e#id)) :: Nil)) |> Ui.blockPointer)
```

1 件だけを、残り時間の棒つきで出す形（保存）。ポーズ中も進めるので、止めない時計 `uiClock` を使います:

```flix
// 列は ToastQueue.empty("system") |> ToastQueue.withVisible(1)
ToastQueue.push(Clock.nowOf(w#uiClock), ToastQueue.toast("save", "保存しました"), w#system)
ToastQueue.view(Clock.nowOf(w#uiClock), w#system, e -> Ui.column(
    Ui.text(Ui.Role.Body, e#payload) :: Ui.progressBar(e#remaining) :: Nil))
```

`news` のカードはテーマに `UiTheme.withBox("news", UiTheme.box(), theme)` が要ります。

## 注意点

`now` は `App.addClock` で進める時計の `Clock.nowOf` です。ポーズ中も出す知らせには、止めない時計を使います。列はセーブに入れません。出る・消える時の動きはまだありません。
