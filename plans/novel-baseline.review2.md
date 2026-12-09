# novel-baseline — ②' 再レビュー（opus・読むだけ）

対象: ③ で直した `plans/novel-baseline.md`（407 行）と notes の「③ 直し」。前回: `plans/novel-baseline.review1.md`（72 点）。

## 総合点: 86 / 100（前回 72）

前回の 10 点は全部入った。形（engine_world は Yarn 一般・2 本のプラグインは親なし・App は Yarn を知らない）は実装へ進めてよい水準。残りは、直しで生まれた小さな穴 2 つ（下げている印の `Some(空) = 全部`・`configOf` の Err の型）と、細かい名前と書き方。

## 前回の 10 点が入ったか

| # | 前回の指摘 | 結果 |
|---|---|---|
| 1 | 直しは毎回元の Program から | 入った（§1b の決まり・見本の例・「2 回続けて当てる」テスト・`applyTo` で元が同じ値のテスト） |
| 2 | `/duck` の既定を全部のバス・remoteHold の道 | 入った（§4）。ただし印の型に新しい穴（下の N1） |
| 3 | message-page の requires を外す | 入った（`recordLine(config, fits, line, w)`・`requires=[]`・§8 の F は D を待たない） |
| 4 | テストを回す場所 | 入った（`bench/dialogue_sample` へ plugin add・CheckCopies） |
| 5 | hideCue の delay・`<<move>>` | 入った（`hideCues(…, delay)`・`hideCuesOfArgs(…, delay)`・§6.1・§9・テスト） |
| 6 | 行の一覧を YarnPatch から分ける | 入った（新しい mod `YarnLines`。形を変えた理由も書いてある。下の N4） |
| 7 | 名前 | 入った（`Param.Erased`・`isTwinShow`・`makeFits`・`estimatedRowsOf`・`varsHandler`/`VarsAccess`・`OfArgs` で 2 組を分けた・`textHashOf`） |
| 8 | configFromJson を 2 つに | 入った（`configOf`・`configOr`・`defaultConfig`）。ただし Err の型（下の N2） |
| 9 | §7 を project.schema.json に | 入った（game-starter 2D・3D だけ・Studio の保存の確かめ） |
| 10 | 行の数の言い直し・未コミットを待つ | 入った（「ゲームが自分で持つ行」約 750・字送り +20・§5 と §8 に待つ事） |

その他（1-3 URL の余計な鍵・1-6 `Option[Yarn.Source]`・1-7 `ed=`・1-8 答えの字・話し手を State へ・テストの期待の字をエディタと同じに・java 1 本の書き方）も全部入った。

## 直しで新しく生まれた穴

- **N1（重い方）`ducked = Option[Set[String]]` の `Some(空) = 全部`**: 空の集合が「全部」を意味するのは読み違えやすく、さらに穴がある。`bus=music` をミキサーに music が無いゲームへ送ると、掛けるバスが全部 missing で空になり、`Some(空)` ＝**全部を 0 にする**事になる（頼んだ物の逆）。直し方は 2 つのどちらか:
  - (a) 要求を受けた時に具体的なバスの集合へ解決して `Set[String]` だけで持つ（空 = 下げていない）。`missing=` の答えを出すには、どのみち要求の時にミキサーを見る必要がある（`App.Internal.RecFields.mixerOf(r)` は `Option[w -> AudioMixer.Mixer \ ef]` で、handleRemote の効果の列 `ef` の中で呼べる。確かめ済み）。
  - (b) 非 pub の enum（`NotMuted | AllBuses | Buses(Set[String])`）にする。
  (a) の方が単純。どちらでも「`bus=` が全部 missing なら何も下げず `ok duck=off missing=…`（か Err）」のテストを足す。§4 の「掛ける前に Doc のバスにあるか見る」が applyAudio の時か要求の時かも、要求の時と書き直す（答えの字に要るため）。
- **N2 `configOf(json): Result[String, Config]`**: docs/error-handling.md の芯は「`Err` の中身は JSON / Doc 由来なら `Util.Json.JsonError`、それ以外は `String`」。Doc の JSON を読むので `Result[JsonError, Config]` にする。同じ理由で `markFromJson(json): State[c]` が黙って既定へ替えるなら、`Option`/`Result` で返すか `configOr` と同じく 1 行言う形に（今のゲームの `Cast.markFromJson(Option[Json]): Mark` は黙る形なので、移す時に揃える）。`Log.fellBack(domain, subject, fallback, reason)` は在る（確かめ済み）。
- **N3 名前の残り（軽い）**:
  - `estimatedRowsOf(size, rubySize, maxWidth, line)` は引数が 4 つで「渡した 1 つの元から求める」`xOf` から外れる。表どおりなら `computeRows`。今のままでも通じるので、どちらかに決めて揃えるだけ。
  - `showCueOfArgs`・`hideCuesOfArgs`・`styleOfArgs` は `xOf(元)` の元が args で、config は追加の引数と読めるので可。
  - `configOf`（IO なし・1 つの JSON から導く）・`configOr`・`defaultConfig`・`makeFits`（述語を組み立てる）・`isTwinShow`・`textHashOf`・`varsHandler`・`VarsAccess` は表に合う。
- **N4 `YarnLines` の名前と置き場**: `YarnLines` は engine に無い（search 0 件）ので重ならない。ただし中身はコマンドの行も含む「ノードの行の一覧」で、Yarn Spinner の line（台詞の行）より広い。`Row` の doc に「台詞とコマンドの行」と書けば足りる。`Yarn.mapLines` は Yarn に、行の一覧は YarnLines に、という分け方は「木を替える物は Yarn・見方は YarnLines」と §1a に 1 行書けば読み手が迷わない。testdata の置き場 `testdata/yarn-patch/hash.json` は hash が YarnLines へ移ったので `testdata/yarn-lines/` に揃える。
- **N5 `Line#source` の Json 化**: "file:行" の字で保つのは良いが、戻す時は最後の `:` で割る（パスに `:` が入る時のため）とテストに 1 行。

## 事実の確かめ（新しく足された主張）

| 主張 | 結果 |
|---|---|
| `YarnCommands.Param.Erased` は公開の alias、`YarnCommands.Args` も公開 | **正**（`Param.flix:25 pub type alias Erased = Field`・`YarnCommands.flix:72 pub type alias Args = Parsed`） |
| `remoteHold` は `DevTools.StateRec` の欄で answerRemote・pollPage が書く | **正**（usages --label の書き 3 か所: pollPage・answerRemote・perfOutcome。perfOutcome でも書くので ducked もそこを通す事を §4 に足す） |
| `Log.fellBack(domain, subject, fallback, reason)` が在る | **正**（engine/core/Log.flix:23。純粋な関数の中なら `Log.fellBackThen` も在る） |
| `bench/dialogue_sample/project.schema.json` が在る | **正** |
| `mixerOf` で要求の時にミキサーを見られる（N1 の (a) の前提） | **正**（`RecFields.mixerOf: Option[w -> Mixer \ ef]`） |

## 残った指摘（優先順）

1. N1: 下げている印を「要求の時に解決した `Set[String]`（空 = 下げていない）」か enum に。`bus=` が全部 missing の時のテスト。missing= を出すのは要求の時と書く。ducked を `perfOutcome` でも通す。
2. N2: `configOf` の Err を `Util.Json.JsonError` に。`markFromJson` の黙る形を揃える。
3. N3〜N5: `estimatedRowsOf` か `computeRows` に決める・`Row` の doc と §1a の分け方の 1 行・testdata の置き場の名前・`Line#source` を戻す時の割り方。

## 人に聞く事への意見（前回から変わったか）

- Q1・Q2・Q3・Q4: 変わらない（計画は意見どおりの形になった）。
- Q7: 形は賛成のまま。ただし「全部」を `Some(空)` で表さない事を条件に足す（N1）。
