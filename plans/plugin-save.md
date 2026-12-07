# Plugin save（セーブ一式を `bin/fge plugin add save` で写す）計画 第 3 版（2026-12-07・review1 70 点・review2 80 点を反映）

状態: 計画のみ。java・go・make・flix は回していない。.flix は Read と grep だけ（hook に止められた後に通した分）。
第 1・2 版は scratchpad（/private/tmp/claude-501/s/836985953111/scratchpad/plugin-save.v1.md・.v2.md）に残した。
人の頼み: 「セーブの Plugin が欲しい」。engine 拡張に当たるので、計画 → レビュー → 人への相談の順（実装はまだ）。
元: plans/plugin.md（#16）・plans/plugin-t2b.md・plugins/README.md・docs/save-compat.md・docs/flow.md「セーブの読み直しの門」・
~/Desktop/engine-bench の Saves.flix 3 本と C2 の src/Save.flix・rpg-starter／sound-novel-starter の Saves.flix・スパイク B・C1・C2 の jsonl。数は plans/plugin-save.notes.md。

## 第 3 版 review2（80 点）への対応表

| 指摘 | 直し | 場所 |
|---|---|---|
| R1 控えが書かれずに消える・既にある控えを見ない・slot | `Keep` は起動の間ずっと持ち、`write` は毎回「控え → 本体」。`load` で控えの道（`.v<版>.bak`・`.broken`）も読み、既にあれば `Open`。slot は `load`／`none(slot)` で 1 度だけ決めて `Pending` が持つ（`request(value, pending)`） | §2.2・§2.3・§3 |
| R2＋R3 測る版が guide で Plugin を指さない・本数と判定 | 測る版は「plugins/save＋guide（test-flow.md ほか）のセーブの行を Plugin へ向け直す」。Plugin 入りを 2 本（D1・D2）流し、採否の決めを先に書いた。決まり 5・6 は担当のコードを読んで判定 | §5 S4・§6 |
| R4 写経元・つづきから・ToString | `Game.app` の本文で `World.initial() |> World.withSave(…)`（引数は変えない）。「つづきから」は `lastRequested` も見る。`Pending` の `ToString` は自前（rev と門の名前だけ） | §2.4・§7 |
| §8 の整理 | 人へ聞く点を 4 つに。旧 4（壊れた字）・旧 5（guide）は計画の中で決めた | §8 |

## 第 2 版 review1（70 点）への対応表

| 指摘 | 直し | 場所 |
|---|---|---|
| M1 未来の版を上書きする（決まり 6 違反） | `load` が読んだ字から「書いてよいか」を決め、`Opened` の `pending` の初めの値に入れる（`Open`・`Keep`・`Block`）。`output` は `Block` の間ずっと書かない。古い版・壊れた字は最初の 1 回だけ読んだ字を控えへ書いてから本体を書く。`load` は `Fs.FileRead` だけ | §2.2・§2.3 |
| M2 pub の数・`write` が赤・`load` を単体で呼べない | pub を数え直して表にした。`write` は非 pub。`load` はテストで `Fs.FileRead` を差し替えて呼ぶ | §2.2・§3 |
| M3 `list` は `encodeList` と重なる・道は engine の決まりがある | `list` を消した。道は `SaveManager.slotPath`。`Codec` は `Format` をそのまま受ける（`name` を持たない） | §2.2 |
| M4 flow の `lastRequested` が無い | 足した | §2.2・§2.4 |
| M5 「2 関数と 1 行」は言い過ぎ・読む場所が決まっていない | 書く量を正直に出し、`Controls.loadDocs` で `load` → Res が `Opened` を持つ形に決めた | §0・§2.4 |
| M6 測り方の前提が古い・お題の取り違え | お題 A（SPEC.md 全部）・S1 の中で測る・C2 の Save.flix の事実・同じ worktree の版＋plugins/save・主指標を採否と決まり 5・6 に | §1.1・§6 |
| 任意 | `Format` をそのまま受けて `withMigration`・`withGameVersion` の包みを消した（pub −2）。`Loaded` に `Refused`。壊れた字も控える。JSON を書く口は 2 案を並べた | §2.2・§2.5 |

## 0. 結論

- 作る: `plugins/save/`（`code: copy`・`uses: ["core"]`・`requires: []`）。写す先は `src/Plugin/Save.flix` と `test/TestPluginSave.flix`。
- Plugin が持つ: 道（`SaveManager.slotPath`）・版つきの包み・読めない時の分け方・古い版と壊れた字の控え・未来の版を上書きしない決め・書けない時の警告・`App.addOutput` への 1 行・読み直しの門の部品。
- ゲームが書く（正直な量）: ① 値の record と `toJson`／`fromJson` ② `Format`（`SaveFormat.make("名前", 版)`）と codec ③ 起動時（`Controls.loadDocs`）で `load` し Res に `Opened` を持たせる ④ World の `pending` の欄 ⑤ 宿で `request` ⑥ Main の `addOutput` 1 行 ⑦ 「つづきから」の出し分けと `continueFrom`。**B の Saves.flix 65 行（共通約 35・固有約 30）のうち、共通の約 35 行が Plugin に移り、手で書く量は約 35 行**になる。
- **engine の pub は足さない**（セーブの仕組みは全部 Plugin の中。`App.Output` の型も広げない）。足す案は 1 つだけ: JSON を書く口 5 本（§2.5・人へ相談）。
- plans/plugin.md の #16（`SaveManager`・`Persistence` へ渡す案）は採れない（`App.Output.write` が `Fs.FileWrite` だけで `SaveFormat.save` を呼べない）。人の了承後に #16 の行を「Plugin.Save（`SaveFormat` の `wrap`／`decodeText` の上・Output は FileWrite のまま）」へ 1 行直す。
- 見積り: Plugin 約 170 行・テスト約 170 行・guide の 1 行・README の 1 行。1 担当・java は check と test で 2〜3 回。

## 1. 事実

### 1.1 担当が書いたセーブ（4 本）

| 本 | 行数 | 中身 |
|---|---|---|
| ~/Desktop/engine-bench/flix/rpg/src/Saves.flix | 78 | 1 枠（saves/bench_rpg.json）。`Rec` を enum に包む。**手で `"version"` を書いて比べる**（`SaveFormat` 不使用） |
| ~/Desktop/engine-bench/spike/b/src/Saves.flix | 65 | 1 枠（saves/save.json）。rpg-starter の Saves.flix を読んで写した形。手で版を比べる |
| ~/Desktop/engine-bench/spike/c2/src/Save.flix | 77 | 1 枠（saves/slot1.json）。**`SaveFormat.make`・`wrap`・`decodeText` を自分で見つけて使い、`JsonCodec.encodeList`・`encodeStringMap` も使う**。ただし書く時は `let _ = forM(…)`（value-discard に当たる形）で、控え・未来の版を断る処理は無い（決まり 5・6 を満たさない） |
| スパイク C1 | 未確認 | jsonl では 98 番の応答で書いた。木の Saves.flix の場所は見ていない |

jsonl の応答番号（assistant の応答の通し番号）:

| 本 | セーブを書いた応答 | 最初の `[check] OK` | 総応答 |
|---|---|---|---|
| B | 102 | 135 | 138 |
| C1 | 98 | まだ無い | 106 |
| C2 | 106 | まだ無い | 117 |

→ **セーブは 3 本とも S1（最初の `[check] OK` まで）の中で書かれる**。S1 で測れる（第 1 版の「C1・C2 に Saves.flix 無し」は古かった）。

**共通（約 35 行）**: 道・版・字と JSON の変換・読み込み・書き込み（`mkDirs("saves")`）・警告・Main への `addOutput`（`saveRev` が 0 なら `""`）のつなぎ。
**違う（約 30 行）**: 保存する record・`toJson`／`fromJson`・保存を要る時・読んだ後の World の作り方。

**気づき**:
- `JsonCodec` には読む口（`intOr`・`stringOr`・`boolOr`・`floatOr`）と、List・Map・Vec2 を書く口（`encodeList`・`encodeStringMap`・`encodeVec2`）があるが、**数・字・真偽・object を書く口が無い**。C2 も B も `Json.JNumber(JsonCodec.intToBd(n))` を `num` と手で包んでいる。
- 決まり 5・6（控え・未来の版を断る）はどの担当も満たさない。Plugin を足す価値はここにある。
- sound-novel-starter は `backupPath`・`keepRefused` を自前で書いている。

### 1.2 engine 側の口（docs/api-digest・docs/save-compat.md）

| 口 | この Plugin での扱い |
|---|---|
| `SaveFormat.make/withMigration/withGameVersion` | ゲームが直に使い、`Format` を `Plugin.Save.make` へ渡す（包みを持たない） |
| `SaveFormat.wrap`・`decodeText`・`versionOf`・`backupPath`（純粋） | `textOf`・`parse`・`load` が使う |
| `SaveFormat.save`・`loadValue`・`saveValue`（`Fs.FileRead + Fs.FileWrite`） | 呼ばない（`App.Output.write` が `Fs.FileWrite` だけ） |
| `SaveFormat.checkSamples(dir, read, format)` | ゲームが直に呼ぶ（Plugin は包みを足さない） |
| `SaveManager.slotPath(n)` = `saves/slot{N}.json` | 道に使う（save-compat.md の例・C2 と同じ。新しい決まりを作らない） |
| `Persistence`・`Saveable` | 使わない（版の仕組みが無い） |
| `App.Output[w] = { keyOf, write = w -> Unit \ Fs.FileWrite, onJump }`・`addOutput`・`Resources.liftOutput` | `output` が作る |
| `Flow.Table.saveRoundTrip = { save, load, unsaved }` | `lastRequested`＋`textOf`／`parse` が部品になる |

### 1.3 他の starter

game-starter・game-starter-3d はセーブ無し。rpg-starter・sound-novel-starter は自前（直さない・担当に開かせない。§5）。どの starter も `SaveFormat.` を呼んでいない。

### 1.4 見に行った回（同じ式を C1・C2・B に当てた）

式: assistant の応答のうち、Bash で `fge api|module|guide|refactor` か engine のパス（flix_game_engine・api-digest）に触れ、かつ引数にセーブの語（SaveFormat・SaveManager・Persistence・Saveable・JsonCodec・DocJson・セーブ・save・Saves.flix）を含む物を、「最初にその語に触れた応答」〜「Save(s).flix を書いた応答」で数える。

| 本 | 最初に触れた応答 | 書いた応答 | 見に行った回 |
|---|---|---|---|
| C1 | 17 | 98 | 17 |
| C2 | 10 | 106 | 10 |
| B | 21 | 102 | 8 |

人の言う C1 約 10・C2 約 5 とは数え方が違う（cd して同じ呼びをやり直した分も数えている）。比べる時は**この式の値だけ**を使う。問いの中身: ① 正規の道（SaveFormat・SaveManager・Persistence のどれ）② Json の値の綴り（`JNumber`・`JObject`・`JArray`）③ ファイルを書く effect のつなぎ（`addOutput`・`liftOutput`・`saveRev`）④ 読めない時・版が違う時の振る舞い ⑤ 読み直しの門に何を渡すか。

## 2. 形

### 2.1 置き場と宣言

```
plugins/save/plugin.json
plugins/save/src/Plugin.flix            （写した時に無ければ。親 mod の 1 行）
plugins/save/src/Plugin/Save.flix       （pub mod Plugin.Save）
plugins/save/test/TestPluginSave.flix
```

plugin.json: `name: save`・`code: copy`・`uses: ["core"]`・`requires: []`・`engine: ""`・`usage`（§2.6）・`summary`（§2.7）。`bin/fge plugin check` が通ること。`plugins/README.md` の一覧へ 1 行。

### 2.2 口（pub の数え直し）

型 4 つ（`Codec`・`Loaded`・`Opened`・`Pending`）と def。**JSON を書く口は §2.5 の案 A（engine の `JsonCodec` に足す）なら Plugin に無く、案 B（足さない）なら Plugin に 5 本**。

```flix
pub mod Plugin.Save {
    use fge::{DocJson, JsonCodec, Log, SaveFormat, SaveManager, App}
    use Util.Json.Json

    /// ゲームが渡す物。format は SaveFormat.make(...) |> withMigration(...) でゲームが作る。
    pub type alias Codec[a] = { format = SaveFormat.Format, toJson = a -> Json, fromJson = Json -> Result[String, a] }

    pub def make(format: SaveFormat.Format, toJson: a -> Json, fromJson: Json -> Result[String, a]): Codec[a]

    /// 字 ⇄ 値（純粋。実機の write と flow の門が同じ物を使う）。
    pub def textOf(codec: Codec[a], value: a): String                 // 包んで字下げ 2
    pub def parse(codec: Codec[a], text: String): Result[String, a]   // decodeText → 書き換え → fromJson

    /// 起動の 1 回。ファイルが無ければ Missing・読めれば Found・未来の版は Refused・JSON でない／形が違えば Broken（理由つき）。
    /// slot はここで 1 度だけ決め、Opened の pending が持つ（request には渡さない）。
    pub enum Loaded[a] { case Missing, case Found(a), case Refused(Int32), case Broken(String) }
    pub type alias Opened[a] = { state = Loaded[a], pending = Pending[a] }
    pub def load(codec: Codec[a], slot: Int32): Opened[a] \ Fs.FileRead

    /// World に持つ「保存を頼む」欄（enum で包む。WhyNot: World の型に record が展開されて重くなる）。
    pub enum Pending[a]                                  // 中身は非 pub（slot・rev・門・頼まれた値）。ToString は自前（§7）
    pub def none(slot: Int32): Pending[a]
    pub def request(value: a, pending: Pending[a]): Pending[a]                // Block の間は変えない
    pub def lastRequested(pending: Pending[a]): Option[a]                     // flow の saveRoundTrip.save 用
    pub def isBlocked(pending: Pending[a]): Bool                              // 未来の版の上書きを止めている間 true（「記録できません」の表示用）
    pub def output(codec: Codec[a], pendingOf: w -> Pending[a]): App.Output[w]
}
```

**pub の実数**: 案 A は def 9（`make`・`textOf`・`parse`・`load`・`none`・`request`・`lastRequested`・`isBlocked`・`output`）、案 B は JSON 5 本を足して def 14。呼ぶテストは下表。

| pub | 呼ぶテスト |
|---|---|
| `make` | 全テストの codec 作り |
| `textOf`・`parse` | 往復・包み・既定値・書き換え・未来の版・壊れた字 |
| `load` | `Fs.FileRead` を差し替えて Missing／Found／Refused／Broken・Older の控え決め |
| `none`・`request`・`lastRequested`・`isBlocked` | rev・Block・最後の頼み |
| `output` | `keyOf` の変わり方・`write` が頼んだ値の字を書く（`Fs.FileWrite` も差し替え） |
| （案 B のみ）`encodeInt`・`encodeFloat`・`encodeString`・`encodeBool`・`encodeObject` | それぞれ `JsonCodec.intOr` などで読み戻す往復 |

- **非 pub**: `write`（`output` の中から呼ぶだけ・pub にすると pub-no-caller で赤）・`gateOf`・`readText`・`ToString` の実装（trait の実装は def の pub-no-caller に数えない見込み。S1 で確かめる）。`pathOf` は作らず `SaveManager.slotPath` を直に使う。
- `Codec` は `name` を持たない（形式の名前は `SaveFormat.make` の名前で、`getName` で引ける）。道は `SaveManager.slotPath(slot)`。設定など 2 本目のファイルは v1 では扱わない（v1.1 で `withPath` を 1 本足す）。
- 名前: `make`・`xOf`（`textOf`）・`parse`・`load`・`none`・`request`。`get*` は使わない。

### 2.3 控えと未来の版（決まり 5・6）

`load` は `Fs.FileRead` で道（`SaveManager.slotPath(slot)`）の字を読み、`Format` の版と照らして「書いてよいか」を決め、`Opened#pending` の初めの値（非 pub の門）に入れる:

| 読んだ物 | `state` | 門 |
|---|---|---|
| ファイル無し | `Missing` | `Open` |
| 同じ版で読めた | `Found(a)` | `Open` |
| 古い版で読めた（書き換え済み） | `Found(a)` | 控えの道 `backupPath(道, 版)` を**読んで既にあれば `Open`**・無ければ `Keep(控えの道, 元の字)` |
| 未来の版 | `Refused(版)` | `Block(版)` |
| JSON でない・形が違う（書き換えの抜けもここに入る） | `Broken(理由)` | `<道>.broken` を読んで既にあれば `Open`・無ければ `Keep(<道>.broken, 元の字)` |

- **`Keep` は起動の間ずっと持つ**（`request` は使い切らない）。`output.write` は `Keep` の間、**毎回「控え → 本体」の順に書く**。控えの中身は起動時に読んだ字で毎回同じなので、何度書いても結果は同じ。跳んだ拍（`onJump = Skip`）で頼みが書かれずに捨てられても、次の書きが控えを書くので、控え無しの上書きは起きない。
- 控えの道に既にある物は起動時に見る（人が古い版のファイルを手で戻した時・版を上げてから下げた時に、前の `.v1.bak`・`.broken` を別の字で上書きしない。決まり 5 の「同じ版の控えが既にあれば写さない」）。**壊れた字の控えも同じ仕組み**（推しどおり控える。2 回目に壊れた時は前の `.broken` を残す）。
- `Block` は起動したままずっと続く: `request` は何も変えず、`keyOf` は `""` のまま。ゲームは `isBlocked` で「新しい版のセーブがあります。記録できません」を出す。新しく始めても前のセーブは消えない。
- `write` は `Fs.FileRead` を要らない（控えの字・道は `Pending` が持つ）。WhyNot（コメントに 1 行）: 起動の後に別のプロセスがファイルを書き換える場合は見ない。
- 書き換えの抜け（ゲームの作り誤り）も `Broken` で控え＋上書きになる。遊ぶ人は控えで救えるが、決まり 4 の見本のテストが先に止める物。
- `write` の失敗は `Log.warn` の 1 行で遊びは止めない。`mkDirs("saves")` を先に呼ぶ。`let _ =` は使わず `match` で受ける（value-discard）。

### 2.4 つなぎ（ゲーム側の写経元）

```flix
// Saves.flix（ゲーム）。record と toJson/fromJson と codec
def codec(): Plugin.Save.Codec[Rec] =
    Plugin.Save.make(SaveFormat.make("my_game", 1), toJson, fromJson)

// Controls.loadDocs（起動の 1 回）で load して Res に持たせる（slot は 1 を渡すのはここだけ）
let opened = Plugin.Save.load(Saves.codec(), 1);

// Game.app の本文だけ変える（引数は変えない。game-starter の World.initial() は引数なしで、テスト・Starts・E2e の呼び手を動かさない）
Resources.of(loaded, World.initial() |> World.withSave(Res.saveOf(loaded)))
// World.withSave(opened) = pending を opened#pending にし、Found(rec) なら continueFrom(rec, w)。Res.saveOf は Res の Opened を読む口（ゲーム側の名前）
// 宿に泊まった所
{ pending = Plugin.Save.request(recOf(w), w#pending) | w }
// タイトルの「つづきから」: Res の state が Found か、同じ起動の中で記録して戻った時は lastRequested(w#pending) が Some なら出す
//（Res の state は起動時の物で古いため）
// Main.flix
App.addOutput(Resources.liftOutput(Plugin.Save.output(Saves.codec(), w -> w#pending)))
// flow の表（読み直しの門）
saveRoundTrip = Some({ save = w -> Plugin.Save.lastRequested(w#pending) |> Option.map(Plugin.Save.textOf(Saves.codec())),
                       load = (text, fresh) -> Plugin.Save.parse(Saves.codec(), text) |> Result.map(r -> continueFrom(r, fresh)),
                       unsaved = … })
```

- 読む場所は **`Controls.loadDocs`（Doc を読む所）に決める**（`load` が `Fs.FileRead` だけなので入る）。`Game.app` の引数は増やさず、Res に `Opened` を持たせる。Res に置くのが「record を World・Res へ直に持たない」決まりに当たるかは S2 で確かめる（当たるなら Res 側も enum で包む）。
- 版を上げる時: `SaveFormat.make("my_game", 2) |> SaveFormat.withMigration(1, 書き換え)`（docs/save-compat.md 決まり 3）。出した版の見本は `test/save-samples/` に置き、ゲームのテスト 1 行で `SaveFormat.checkSamples("test/save-samples", codec()#fromJson, codec()#format)`。ゲームの版の上げ忘れを止めるテスト（決まりの `testSaveGameVersionMatchesFlixToml`）もゲームが写す。
- 決まり 1（id で持つ）・4（見本）・7（フラグで潰さない）はゲームの設計。README に 3 行で再掲する。

### 2.5 JSON を書く口: 2 案（どちらでも §2.2 の口は決まる）

| | 案 A（推し・人へ相談） | 案 B（足さない場合） |
|---|---|---|
| 置き場 | engine の `JsonCodec` に `encodeInt`・`encodeFloat`・`encodeString`・`encodeBool`・`encodeObject(List[(String, Json)])` の 5 本（既存の `encodeList`・`encodeStringMap`・`encodeVec2` と綴りをそろえる・core・純粋・汎用） | `Plugin.Save` に同じ名前・同じ型で 5 本 |
| Plugin の pub | def 9 | def 14（上の表の下の 5 行） |
| 効く所 | セーブ以外（Doc の書き出し・flow の語彙・設定）でも同じ `JNumber(intToBd(n))` が書かれている穴が埋まる | engine に触れない |
| 条件 | **S1（実装）の前に人が決める**。写した Plugin は後で直せず、後から足すと 2 版目の写しが「元と違う」で止まる | 後で engine に入った時は `Plugin.Save.encode*` を消して呼びを `JsonCodec.encode*` へ（名前が同じなので置換だけ） |
| 測る時 | 測る版は案 B（C1・C2 の engine との違いを plugins/save の 1 点にするため）。案 A は別に 1 回 | そのまま |

どちらでも `Codec`・`load`・`Pending`・`output` の口は同じ。Float は両案に入れる（`float` を後から足すと 2 版目で止まるため）。DocSpec で欄の並びから書く案（ゲームが欄を 1 つ書くだけ）は v1 では採らない（Map・record の List の欄が無く RPG の持ち物が書けない）。

### 2.6 usage

`Plugin.Save.make(SaveFormat.make("名前", 版), toJson, fromJson)` → 起動 `Plugin.Save.load(codec, 1)`・保存したい所 `Plugin.Save.request(1, 値, w#pending)`・Main `App.addOutput(Resources.liftOutput(Plugin.Save.output(codec, w -> w#pending)))`

### 2.7 summary（約 110 字）

`セーブ・ロード・続きから・宿で記録。値⇄JSON の 2 関数を書けば、版つきの包み・古い版の控え・未来の版を上書きしない決め・書けない時の警告・App への 1 行・読み直しの門の部品まで写す。Plugin.Save（写して使う）`
（「スロット」は v1 が番号だけなので入れない。`plugin list` と `guide セーブ` の両方で当たることを S4 で確かめ、guide の plugin 節の表へ「セーブしたい → `bin/fge plugin add save`」の 1 行と keywords「セーブ・ロード・続きから・記録・save」を足す。）

## 3. テスト（TestPluginSave。ゲームの Mod を引かない・1 テスト 1 アサート）

玩具の record `{ hp, name, bag }` で。`Fs.FileRead`・`Fs.FileWrite` は handler で差し替える（前例: engine/test/TestContentCache.flix の `def read(path, k) = k(Option.toOk(missing(path), lookup(path)))`）。
- handler は `if`・`match` で道を分けず、**`Map[String, String]` を引く形**にそろえる（test-branch）。書かれた物を受ける handler は `Ref` に足すだけ。比べるのは「道 → 字」の Map を直の値で（test-calc。List の加工をしない）。
- handler は効果の操作を全部書く要がある。`Fs.FileRead`（read・readLines・readBytes）と `Fs.FileWrite` の一覧は S1 の先頭で `bin/fge api` で確かめる。
1. 往復 `parse(textOf(v)) == Ok(v)`（本命）
2. `textOf` が包み（format・version・data）を持つ
3. 欄が足りない古い字を既定値で読む（決まり 2）
4. 版 1 → 2 の書き換えを通して読める
5. 未来の版は `parse` が Err
6. JSON でない字・形の違う字は Err
7. `load`（`FileRead` を差し替え）を 4 テストに分ける: 無い → `Missing`／読める → `Found`／未来の版 → `Refused(9)`／壊れた字 → `Broken`
8. 古い版を読んだ `load` の `pending` で `output.write` を **2 回**呼ぶと、**2 回とも**控えの道に元の字が書かれ、その後に本体が書かれる（`Keep` は使い切らない。別のテストに分ける: 控えの道・本体の字）
9. 控えの道に既に字がある古い版の `load` は、控えを書き直さない（`output.write` の受けに控えの道が出ない）。壊れた字の `.broken` も同じ
10. `Refused` から作った `pending` で `request` しても `keyOf` は `""`・`isBlocked` が true
11. `request` で rev が進む（`keyOf` が "1" → "2"）・`none(1)` は `""`・`lastRequested` は request 後 `Some`・`none(1)` と `load` 直後は `None`
12. `output.write` が頼んだ値の `textOf` と同じ字を `saves/slot1.json` へ書く（`Fs.FileWrite` の差し替えで受けた道と字を比べる）
13. 書く口（案 B なら `encodeInt` など 5 本）が `JsonCodec.intOr`・`floatOr`・`stringOr`・`boolOr` で読み戻せる
14. `Pending` の `ToString`（`toString`）に起動時に読んだ字が出ない（rev と門の名前だけ）

## 4. 他の決まりとの整合

- 配る AGENTS は足さない。テンプレは触らない。layers.json の例外なし。ゲームから見える Mod 名は `Plugin.Save` のまま。
- engine の pub: セーブ本体は 0。足すのは §2.5 案 A の 5 本だけで、人の了承が出るまで入れない。
- 決まり 5（控え）・6（未来の版を上書きしない）・2（既定値）・3（書き換え）・8（`textOf`／`parse`／`lastRequested`）を構造で満たす。
- `PluginDecl` の検査（`uses` は core・未知の scope なし）は既存と同じ。

## 5. 段取り

| 段 | 内容 | 担当・門 |
|---|---|---|
| S0 | 第 2 版のレビュー（§2.3 の門と `Opened` を Res に置く形・§2.5 の案） | opus・80 点未満なら直す |
| 人 | §8 の問 1〜3 に答える（特に案 A） | 親 |
| S1 | `plugins/save/` を作る（worktree を立てて最初に `make worktree-seed`）。`bin/fge plugin check`・`bin/fge check`・`make test-<name>`（java 1 本） | sonnet |
| S2 | 使い捨てのゲーム（game-starter の `make new-game`）へ `bin/fge plugin add save`。`Controls.loadDocs` で `load`・Res に `Opened`・`bin/fge check` と `make test` が緑・2 回目の `plugin add` が「済み」。Res に置く形が「record を直に持たない」決まりに当たらないかを確かめる | 同じ担当 |
| S3 | 実機の道を 1 回: 起動時に `request` を 1 回呼ぶ最小の World で ① 保存 → 再起動 → `Found` ② v1 を書いて版を 2 へ上げて起動 → 控え `.v1.bak` ができ本体が書き換わる ③ 未来の版を置いて起動 → `Refused`・`request` しても元のファイルが変わらない | 同じ担当（java 2 本まで） |
| S4 | **guide の向け直し**: agents-pack/guide/test-flow.md のセーブの行（`SaveManager.write`・`Persistence.save`・`SaveFormat.save` を指す行。`save` は `addOutput` から呼べず誤った道）を `bin/fge plugin add save` へ向け直し、`SaveFormat` の行は見本・版の上げ方だけ残す。guide の plugin.md の表に「セーブしたい → `bin/fge plugin add save`」の 1 行と keywords「セーブ・ロード・続きから・記録・save」。あわせて README・docs/save-compat.md の末尾に 3 行・plans/plugin.md の #16 の 1 行（人の了承後）・`make sync-agents` | 同じ担当 |
| S5 | レビュー（仕様漏れ・リファクタ）・コミット | opus。コミットは親 |

依頼文に必ず書く 3 つ: ① 段（S0〜S5）② 引き継ぎメモ `plans/plugin-save.notes.md` ③ 親が引いた `Mod.名前`（`SaveFormat.make`・`decodeText`・`wrap`・`versionOf`・`backupPath`・`SaveManager.slotPath`・`App.Output`・`App.addOutput`・`Resources.liftOutput`・`JsonCodec.intOr`）とファイル（src/engine_world/SaveFormat.flix・SaveManager.flix・App.flix）。**依頼文に「templates/rpg-starter・sound-novel-starter の Saves.flix を開かない（参考はこの計画の要約だけ）」を明記する**。絵は触らない。

## 6. スパイクの測り方

- **お題**: ~/Desktop/engine-bench/spike/c1/SPEC.md の**お題 A（全部）**。頼み文は C1・C2 と同じ物をそのまま渡す（MINI-SPEC.md ではない）。
- **engine の版（差は 1 つのまとまり）**: C1・C2 が使った worktree（`.claude/worktrees/agent-a9cf9cc8220f86d89`・コミット 0fb9f6e8f「talk-discovery 試作」）に、**「plugins/save ＋ guide（test-flow.md ほか）のセーブの行を Plugin へ向け直す」**を足した版（案 B。JSON を書く口は Plugin 内）。guide を直さないと `guide セーブ` が `SaveManager.write`・`Persistence.save`・`SaveFormat.saveValue` を指し、担当は Plugin を見ずに自前へ倒れる（C1・C2 と同じ）。main から作らない。skills・モデル・effort も C1・C2 と同じ。
- **本数**: Plugin 入りを **2 本（D1・D2）**流し、比べる相手の C1・C2（2 本）と並べる。1 本だと採否が偶然か分からない。java は 1 本ずつ・時間は倍（人へ聞く点 4）。
- **区間**: 最初の `[check] OK` まで（S1）。セーブは S1 の中で書かれる（B 102・C1 98・C2 106 番）。C1・C2 はまだ `[check] OK` に届いていないので、届くまで待つか「セーブを書いた応答」までで比べる。
- **採否の決め（先に書く。結果を見てから変えない）**:

| 結果 | 決め |
|---|---|
| D1・D2 の 2 本とも `plugin add save` を採り、決まり 5・6 を満たす | 採用（engine に入れる） |
| 1 本だけ採る | summary と guide の行を直し、もう 1 本流す |
| 0 本 | 入口（`plugin list`・guide）を見直す。Plugin の口の直しはその後 |

- **主の指標**:

| 指標 | 数え方 | 期待 |
|---|---|---|
| `plugin add save` を採ったか | Bash に `plugin add save`・`src/Plugin/Save.flix` ができた | D1・D2 とも採る |
| 決まり 5・6 を満たすか | **担当のコードを読んで判定**（版を比べて書かない所・控えを書く所があるか）。C1・C2・B は読む（C2 は控えも未来の版を断る所も無い）。D1・D2 は「`src/Plugin/Save.flix` が元のバイトのまま」＋「Main の `addOutput` が `Plugin.Save.output` を通す」で満たすと見なし、仕組み自体は S3 の 3 つの確かめで 1 回だけ実機で見る（宿まで歩く実機のスクリプトは重く、flow は `addOutput` を流さない） | Plugin を使えば満たす |
| lint の赤（value-discard・pub-no-caller など）の数 | セーブの mod に出た赤 | 減る（C2 は `let _ = forM(…)` で value-discard に当たる形） |

- **参考の指標**（雑音が大きい。**D1・D2 の平均と C1・C2 の平均を並べるだけで、差で採否を決めない**）: 見に行った回（§1.4 の式。C1 17・C2 10・B 8）・手で書いた Saves の行数（B 65・C2 77・rpg 78 → 目標 35 以下）・「セーブを書き始めた」から「`saveload` が緑」までの応答数。C2 は Plugin なしでも `SaveFormat.wrap`・`decodeText` を自分で見つけたので、見に行った回の差は小さく出る見込み。

## 7. 危うい所（レビューの的）

- `Opened` を Res に置く形が world-resource の決まりに当たるか（S2）。
- `Loaded[a]` が型変数つき enum で、`Opened[a]`（record の alias）が型検査で扱いやすいか。
- 差し替え handler の書き方は §3。
- `Keep` の控えの字を `Pending` が起動の間ずっと持つ分のメモリ（セーブ 1 本の字）。World が `ToString`（flow の `expect world=`・世界の要約）に出る時に字が載らないよう、`Pending` の `ToString` は自前で rev と門の名前だけ出す。`Eq` が要るか（World を比べる所）は S1 で確かめる。
- ブラウザ版（WebFs）は `saves/` の下しか残らない。`.broken`・`.v1.bak` も `saves/` の下になる（道が `saves/slot1.json` の隣）。

## 8. 人へ聞く点（4 つ）

1. **JSON を書く口 5 本を `JsonCodec` に足してよいか**（案 A・推し。S1 の前に要る）。
2. 道を `SaveManager.slotPath`（`saves/slot1.json`）に揃え、形式の名前（`SaveFormat.make` の名前）と分けてよいか。設定など 2 本目の道は v1.1 の `withPath`。
3. 測る engine を C1・C2 と同じ worktree の版＋「plugins/save と guide の向け直し」（案 B）にしてよいか（main からでなく）。
4. 測りで Plugin 入りの担当を **2 本（D1・D2）**流してよいか（java は 1 本ずつ・時間は倍。1 本だと採否が偶然か分からない）。

計画の中で決めた物（人へ聞かない）: 壊れた字は控える（`.broken`・既にあれば残す）。guide は「plugin 節の表に 1 行・keywords」に加えて **test-flow.md のセーブの行を Plugin へ向け直す**（engine の文書の直し。`save` は `addOutput` から呼べず今の行は誤った道を指す）。

## 9. 触らない物

engine/・engine_world（今の pub 0。案 A を人が採るまで）・layers.json・templates/*・agents-pack/AGENTS.core.md・既存の `Plugin.*` の Mod 名。

## 人の決め（2026-12-07）
- JSON を書く口は engine の JsonCodec に 5 本足す（案 A）。
- 残る 3 点（道は SaveManager.slotPath・測る engine は C の worktree＋Plugin＋guide の向け直し・Plugin 入りを 2 本）は計画の推しで進める。

- 人の決め（2026-12-07）: セーブの Plugin に画面（続きからのメニュー・枠選び・セーブ表示）は入れない。v1.1 でも足さない。画面は各ゲームの担当が自分の画風で描く。
- 人の決め（2026-12-07）: encodeFloat に NaN・無限大が渡ったら null を書く（落ちない）。実装レビュー 78 点の直しは java の 3 本目として了承を得て走らせた。
