# 書体の選び方と取り方

ゲームの画面を作り始める前に、画風に合わせて書体を選ぶ。道具は `bin/fge font`。

## 手順

1. `bin/fge font search <雰囲気や場面の語>`（例 `ホラー`・`丸ゴシック`・`ドット絵`）で候補を引き、出てくる一覧の絵（`docs/gallery/fonts/`・1 枚に 4 書体）の、示された位置を見る。
2. 本文の書体を先に決める。次に見出し・題字・数字。
3. `bin/fge font plan --role Body=<id>:<太さ> …` で取る物の表（ファイル・取り先・MB・ライセンス）と plan ID を出す。
4. 表をそのまま人に見せて「次の書体をダウンロードしてよいですか」と 1 回聞く。plan ID は何を取るかを固定する物で、許可の証拠ではない。
   無人の実行・ベンチは、人の依頼文に許可がある時だけ取る。
5. はい、なら `bin/fge font add --plan <ID> --reason "<選んだ理由 1 行>"`。

`add` が書く行の `fontSize`（字の元の絵の大きさ）は、なめらかな書体が 48、ピクセル書体が元の大きさ。60 では 1 書体の絵が 4 倍（約 64MB）になり、ブラウザの上限が 4096 の端末で字が出ない。大きくしたい時は `add` の後に project.json の値を書き替える。

取った物は `$FGE_HOME/fonts` に残り、次のゲームでは通信なしで `bin/fge font add <id>:<太さ> --role Body --reason …` で入る。

| したいこと | 打つ物 |
|---|---|
| 候補の見本の場所を引く（通信も java も要らない。カタログの書体だけ） | `preview <id> <id>…`（載っている一覧の絵と位置を出す） |
| 書体の状態 | `fontSelection` が `required` で未選択なら check・描き出し・起動が止まる。仮（`--provisional`）は配布だけ止まる |
| 許可が取れず仮に決める（配布は止まる） | `add --provisional …`（`--plan` の形は許可がある時、名前の形は通信なし） |
| 同梱の PixelMplus10 を使う（ドット絵） | `add PixelMplus10 --role Body --reason …`。公式のライセンス文をまだ同梱していないので仮扱い（配布は止まる） |
| 選んだ役割を替える | その役割を名指しする。省いた役割は、まだ選んでいない行と仮の行だけを書く |
| 手持ちの書体を使う | `add <ファイル> --license <ライセンス文> --role <役割> --reason …`（OS の書体の写しは入れない） |

## 無い字

よく使う記号のうち書体に無い字は `info` の「無い字」の行と、`add` の知らせに出る。文言で使わないか、別の書体にする。

| 書体 | 無い字 |
|---|---|
| zen-kaku-gothic-new・zen-maru-gothic・zen-old-mincho | ―（U+2015）・～（U+FF5E） |
| mochiy-pop-one | ※・★ |
| yuji-syuku | 〜（U+301C） |
| pixelmplus10 | —（U+2014）・〜（U+301C） |

見本（docs/gallery/fonts/）の見出しで「―」が空くのは、この 3 書体に字が無いため。

## 役割

| 役割 | project.json の行の名前 | 省いた時 |
|---|---|---|
| Body（本文・台詞） | `default` | 省けない（他の役割だけ足す時は別） |
| Strong（本文の Bold。見出し・ボタン） | `strong` | Body の系統の Bold（Klee One は SemiBold。太い物が無ければ Body） |
| Display（題字） | `display` | Strong |
| Numeric（数） | `numeric` | Body |

1 ゲームはファイル 4 本まで・合計 12MB を超えたら `add` が知らせる。可変フォントはカタログに入れない。

## `Theme.flix` の 1 行

`add` は `<ゲーム>/src/Theme.flix` の目印の下の 1 行を書き替える。目印の行がちょうど 1 つあり、下の行が次の 2 つの形のどちらかの時だけ書き替える
（違えば何も書かずに止まり、入れる行を示す）。

```flix
    // fge font: 下の 1 行は fge font add が書き替える
    UiTheme.customPixel("default", 10.0, palette)
    // なめらかな書体の時: UiTheme.custom("default", 23.0, palette) |> UiTheme.scaledTo(300.0)
```

ドット絵は `customPixel(元の大きさ)` で `scaledTo` をかけない。なめらかな書体は 720 の値で組んで `scaledTo(designHeight)`。

## 場面ごとの目安（画面の高さ 720 の px・大きさは TV 基準）

| 場面 | 系統 | 大きさ | 太さ | 色の差 | 行の高さ | 字間 | 1 行の上限（日本語） |
|---|---|---|---|---|---|---|---|
| 台詞・説明 | ゴシック・丸ゴ・明朝 | 23 以上 | Regular〜Medium | 4.5:1・下地の板 | 1.5〜1.8 | 0〜0.05em | 台詞 30 字・説明 40 字 |
| 注釈 | 本文と同じ | 18 以上 | Regular | 薄くても 4.5:1 | 1.4 | 0〜0.02em | 40 字 |
| 見出し | 本文の Bold | 32 前後 | Bold | 本文と同じ字の色 | 1.3 | 0〜0.02em | 20 字 |
| 題字 | 雰囲気で自由 | 46 以上 | 自由 | 3:1 以上＋アウトラインか影 | 1.2 | 自由 | 12 字 |
| ボタン・メニュー | ゴシック・丸ゴ | 23 | Bold | 選択は色＋形 | 1.2 | 0〜0.05em | 12 字 |
| HUD の数 | 数字の幅がそろう物 | 18 以上・主役は 32 以上 | Medium〜Bold | 4.5:1＋アウトラインか板 | 1.2 | 0 | — |
| ルビ | 本文と同じ | 本文の半分（慣習） | Regular | 本文と同じ | 本文の行間に収める | 0 | 親の字の幅 |
| ドット絵 | ピクセル書体 | 元の大きさの整数倍だけ | Regular | 1px の影かアウトライン | 整数 px | 整数 px | 枠の幅÷字の幅。ルビは付けない |

| 遊ぶ所 | 下限 | 本文の目安 |
|---|---|---|
| TV | 18 | 23 |
| PC | 12 | 15 |
| 携帯機（1280×800） | 9（推奨 11） | 14 |
| スマホ | 21〜48（指針で違う） | 32 |

`bin/fge` の読みやすさの検査（V4）が見る下限は 720 で 12（PC）と、ドット絵の元の大きさだけ。**TV の 18・携帯機・スマホは見張られないので実寸で見る。**

## 雰囲気から引く

| ジャンル・雰囲気 | 題字・見出し | 本文・台詞 | 数字・HUD |
|---|---|---|---|
| 王道ファンタジー | kaisei-tokumin | zen-kaku-gothic-new / zen-old-mincho | mplus1p |
| 暗いファンタジー・ホラー | shippori-mincho | shippori-mincho | zen-old-mincho |
| 和風・時代物 | yuji-syuku | klee-one / shippori-mincho | kaisei-decol |
| 恋愛・ノベル・日常 | kaisei-decol | klee-one | zen-maru-gothic |
| かわいい・子ども | mochiy-pop-one | zen-maru-gothic | zen-maru-gothic |
| アクション・格闘 | dela-gothic-one | mplus1p | dela-gothic-one |
| SF・サイバー | ibm-plex-sans-jp | ibm-plex-sans-jp | ibm-plex-sans-jp |
| 戦略・経営・情報が多い | zen-kaku-gothic-new | biz-udp-gothic | biz-udp-gothic |
| ドット絵 | dotgothic16 / pixelmplus10 | dotgothic16 / pixelmplus10 | 本文と同じ書体の整数倍 |
| 手書き・絵本 | yusei-magic | klee-one | zen-maru-gothic |

避ける: テンプレートの仮の書体のまま出す／筆・飾り書体で台詞を書く／下限を割る注釈／ピクセル書体の半端な倍率／絵の上に下地なしの字。

## 安全と記録

- 取得はカタログの commit 固定の URL だけ。https で、ホストは `raw.githubusercontent.com` だけ。転送先も同じ規則で確かめる。
- 一時フォルダへ取り、バイト数・git blob の SHA-1・SHA-256 が合ってから置き場へ移す。
- ゲームの `assets/fonts/<id>/` にライセンス文を一緒に置き、project.json の `fonts[]` に `license`・`licenseSha256`・`source`・`sha256`・`reason` を書く。
- 字を削る（サブセット化）はしない（OFL の改変になり、予約名のある書体は改名が要る）。
