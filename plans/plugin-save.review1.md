# plugin-save 計画 第 1 版 レビュー 1（2026-12-07・opus・読むだけ）

**点数: 70 / 100**（80 点に届かない。下の「必ず直す」6 点を直して再レビュー）

照らした物: plans/plugin-save.md・.notes.md・plugins/README.md・plugins/{vitals,grid-move,platformer-body}・plans/plugin.md の #16・
docs/api-digest/engine.md（JsonCodec）・engine_world.md（SaveFormat・SaveManager・App.Output・DocSpec・DocField・Flow.SaveRoundTrip）・
docs/save-compat.md・templates/game-starter/{src/Main.flix,src/Game.flix,lint/rules.flix}・bin/lint-rules/{verb-names,value-discard,scopes}.json・
~/Desktop/engine-bench/spike/{c1/SPEC.md,MINI-SPEC.md,c2/src/Save.flix}・スパイク B・C1・C2 の jsonl（python3 -I で順番だけ抜いた）。
java・go・make・flix は回していない。.flix への grep は 1 回（スパイクのゲームの Save.flix の呼び。hook に止められた後に通した）。

## 1. 良い所

- 事実（§1）が実物から取れている。`App.Output.write` が `Fs.FileWrite` だけで `SaveFormat.save` が呼べない、を決めの要に置いたのは正しい。
- `SaveFormat.wrap`・`decodeText`（純粋）の上に組み、実機の書き込みと flow の saveload が同じ `textOf`／`parse` を使う形は筋が良い。
- `Pending` を enum にする（record-wrap の WhyNot）・テストがゲームの Mod を引かない・engine の pub 0・テンプレを触らない、は決まりに合う。

## 2. 必ず直す（6 点）

### M1. 未来の版を上書きする今案は docs/save-compat.md 決まり 6 に反する。engine を広げずに直せる
決まり 6 は「新しく始めても前のセーブを消さない」。今案（`.refused-v*.json` へ写してから上書きを許す）は、Plugin を入れたゲームが**構造で決まり 6 を破る**。
直し方（engine の pub 0 のまま・`SaveFormat.save` と同じ振る舞いになる）:
- `load` は起動時に読んだ字から「書いてよいか」を決め、それを `Pending` の初めの値に入れる: `Plugin.Save.pendingFrom(loaded)`。
  中身（非 pub）は `Fresh`（無い・同じ版）・`Older(version, 元の字)`・`Future(version)`。
- `output` の `keyOf` は `Future` の間はずっと `""`（書かない）。`write` は `Older` なら最初の 1 回だけ `backupPath(道, version)` へ元の字を書いてから本体を書く。
  控えに要る「今のファイルの字」は起動時に読んだ物を持っているので、`write` に `Fs.FileRead` は要らない。
- これで `load` は **`Fs.FileRead` だけ**になる（今案は `+ Fs.FileWrite`）。game-starter は Doc を読む `Controls.loadDocs` から呼べ、`.refused` の写しも要らない。
- 「起動の後に別のプロセスがファイルを書き換える」は見ない（WhyNot に 1 行）。

### M2. pub の数が合っていない・`write` が pub-no-caller で赤になる
§2.2 の pub は def 16 本＋型 3 つ（`Codec`・`Loaded`・`Pending`）で、「13 本・全部テストが呼ぶ」と合わない。
game-starter の `pubNoCaller` は「定義元の mod の外（src/ と test/）から呼ばれない pub」を止める。テストからの呼びは数えるが、
- `write` は `output` の中からしか呼ばれない（同じ mod）→ **写した直後から赤**。非 pub にする。
- `load` は §3 で「Fs が要るので単体テストに置かない」→ ゲームが呼ぶまで赤。README の「1 つずつ足しても緑」が崩れる。
  テストで `Fs.FileRead` を handler で差し替えて呼ぶ（engine/test/TestContentCache.flix などに前例あり・quality-assurance の effect ハンドラのモック）。
  そうすれば `readText` を pub にする迷い（§3 の 7）も消える。
- `pathOf`・`list` は下の M3 で消すか非 pub に。数え直して表にする（pub 名・呼ぶテスト名）。

### M3. 口の重なり: `list` は `JsonCodec.encodeList` と同じ。道は engine に決まりがある
- `JsonCodec.encodeList(encodeEntry, entries)`・`encodeStringMap`・`encodeVec2` は既にある（api-digest engine.md 767〜776 行）。
  スパイク C2 の Save.flix もこれを使っている。`Plugin.Save.list` は同じ物の 2 本目 → 消す。§1.1 の「書く口が無い」は「**数・字・真偽・object を書く口が無い**」に直す。
- 道 `saves/<name>-<slot>.json` は `SaveManager.slotPath(n) = saves/slot{N}.json`（save-compat.md の例・C2 も `saves/slot1.json`）と別の決まりを作る。
  さらに `name` を形式の名前（`SaveFormat.make` の name）と道の名前の 2 役にしている。→ 推しは §4 の問 2。
- `Codec` が `format` と `name` を両方持つのは重なり（`SaveFormat.getName` で引ける）。

### M4. flow の saveload に要る口が無い
§2.4 の `saveRoundTrip.save = w -> pendingValueOf(w) |> …` の `pendingValueOf` が §2.2 に無い（`Pending` の中身は非 pub）。
`pub def lastRequested(pending: Pending[a]): Option[a]` を足す（テストは request の後に Some・none/pendingFrom の直後は None）。
これが無いと担当は `Pending` を開けられず、World に保存値を別の欄で二重に持つ。

### M5. 「ゲームが書くのは 2 関数と 1 行」は言い過ぎ。読む場所が決まっていない
ゲームが書くのは実際には ① 値の record と toJson/fromJson ② codec ③ 起動で `load` し World まで運ぶ ④ World に `pending` の欄 ⑤ 宿で `request` ⑥ Main の `addOutput` 1 行 ⑦ タイトルの「つづきから」の出し分けと `continueFrom`。
§2.4 は `Game.app(…, loaded)` と書くが、game-starter の `Game.app(loaded: Res.Res)` はテスト・flow・E2e と共有で、引数を足すと全部の呼び手が変わる。
→ usage と guide に**置き場を 1 つに決めて書く**: 「`Controls.loadDocs` で `Plugin.Save.load` を呼び、Res に `Loaded` を持たせ、`World.initial` の `pending` は `Plugin.Save.pendingFrom(loaded)`」（M1 で load が FileRead だけになるので loadDocs に入る）。
Res に置くのが world-resource（record-wrap）に当たらないかは S2 で確かめる項目に足す。§0 の言い方も「ゲームが書く量は B の 65 行 → 約 35 行」程度に下げる。

### M6. 測り方の前提が古い・お題を取り違えている（§1.1・§6）
- jsonl の順番（assistant の応答の番号）: **B は 102 番で Saves.flix を書き、最初の `[check] OK` は 135 番。C1 は 98 番・C2 は 106 番で Save.flix を書き、まだ `[check] OK` が無い**（C2 の src/Save.flix は 77 行・14:55 に出来ている。§1.1 の「C1・C2 に Saves.flix 無し」は古い）。
  → セーブは 3 本とも **S1 の中**で書かれる。S1 で測れる。§6 の「S1 の比べは C1・C2 の `[check] OK` までで切る（それ以降のセーブは別の段）」は逆で、S1 の比べにセーブが入る。S2 は要らない。
- お題は **SPEC.md のお題 A（全部）**。§6 の「A-mini の RPG」は MINI-SPEC.md（町と野原だけ）で別物。頼み文は C1・C2 と同じ SPEC.md を渡すと書き直す。
- 「違うのは plugins/save の 1 点だけ」にするには、engine を **C1・C2 が使った talk の打ち手入りの worktree の engine の版＋plugins/save** にする（main から作ると talk の差が混ざる）。版（コミット）を §6 に書く。
- C2 は Plugin なしでも `SaveFormat.wrap/decodeText` を自分で見つけ 77 行で書いた（`let _ = forM(…)` で value-discard に当たる形も入っている）。「見に行った回」の差は小さく出る見込み。
  主の指標は「`plugin add save` を採ったか」と「決まり 5・6 を満たすか（Plugin なしでは 3 本とも満たさない）」・「value-discard など lint の赤の数」にし、回数は参考に下げる。
- 「見に行った回」の数え方を C1・C2・B に**同じ式で当て直した値**を表に入れる（今は生の 18・18・13 と人の言う 10・5 が並んでいて比べられない）。数える区間は「最初にセーブの語に触れた応答」〜「Save(s).flix を書いた応答」。

## 3. 直すと良い（任意）

- `withMigration`・`withGameVersion` の包みを持たず、`make(format: SaveFormat.Format, toJson, fromJson)` で engine の `Format` をそのまま受ける案も比べる（pub −2・save-compat.md の文と同じ綴りで読める）。見に行く回を減らす目的なら今案のままでも良い。どちらかを理由つきで書く。
- `Loaded` は `Missing | Found(a) | Refused(Int32) | Broken(String)` に分ける（M1 の `Future` と同じ物。タイトルに「新しい版のセーブがあります」を出せる）。
- 壊れた字（JSON でない）を上書きする前の控えも `Older` と同じ道で 1 回残すかを決める（決まり 5 の外だが、遊ぶ人の救いになる）。
- `write` の失敗は `Log.warn` で 1 行・遊びは止めない。`let _ =` を使わない（value-discard）。`mkDirs("saves")` を忘れない（C2・B と同じ）。
- テスト 8 の「request ごとに keyOf が変わる」は 2 回の keyOf を直の値で比べる（rev が "1" → "2"）。List の加工・分岐を使わない（test-calc・test-branch）。
- summary の「スロット」は v1 が番号だけなので「1 枠〜複数枠」程度に。`bin/fge plugin list` で C1・C2 が grid-move を採れた実績があるので入口は足りている。

## 4. §8 の決めきれない 5 点への推し

1. **Output を広げるか → 広げない。** M1 の形（起動時に読んだ字で書いてよいかを決め、`Pending` に持つ）で `SaveFormat.save` と同じ振る舞いが Plugin の中で出来る。engine の pub の型の変更は要らない。
2. **道 → `SaveManager.slotPath(slot)`（`saves/slot1.json`）を既定にし、形式の名前とは分ける。** 設定など 2 本目のファイルは `Codec` に道を明示で渡す（`withPath("saves/settings.json")` 1 本）。engine の決まり・save-compat.md の例・写経元と揃い、新しい決まりを作らない。
3. **`Refused(version)` を分ける。** M1 で要る区別と同じ物。
4. **Float → JSON を書く口をどこに置くかと一緒に決める。** 下の engine 拡張を採るなら `JsonCodec.encodeFloat` が自然に入る。Plugin に置くなら `float` も最初から入れる（写した物は後で直せないので、後から足すと 2 版目の写しが「元と違う」で止まる）。
5. **guide → plugin 節の表に「セーブしたい → `bin/fge plugin add save`」の 1 行と、guide の keywords に語を足すだけで良い。** 配る AGENTS には足さない（今案どおり）。

## 5. engine 拡張にするか Plugin で済ますか

- **セーブの仕組み（包み・控え・未来の版・Output へのつなぎ）は Plugin の中で済ます**（M1 で engine の型を広げる理由が無くなる）。
- **JSON を書く 1 行の口は engine の `JsonCodec` 側の穴**。`encodeList`・`encodeStringMap`・`encodeVec2` があるのに数・字・真偽・object が無いのは片手落ちで、セーブ以外（Doc の書き出し・flow の語彙・設定）でも同じ `JNumber(JsonCodec.intToBd(n))` が書かれている。
  推し: **人へ相談して `JsonCodec.encodeInt`・`encodeFloat`・`encodeString`・`encodeBool`・`encodeObject(List[(String, Json)])` の 5 本を足す**（既存の `encode*` の綴りに揃う・汎用・純粋・層は core）。採れれば Plugin から `int/bool/str/obj/list` の 5 本が消え、pub は約 10 本になる。
  Plugin は写した後に直せないので、**この決めは S1（実装）の前に済ませる**。断られたら Plugin に 4 本＋float を置く（名前は `encode*` に揃える）。
- 別案（人へ問うだけ・v1 では採らない）: `DocField` は欄ごとに get と set を持つので、`DocSpec.toJson(spec, rec)` を 1 本足せば、ゲームは toJson/fromJson の 2 関数の代わりに Doc と同じ欄の並び 1 つを書くだけになり、欄が無い時は seed の値で読む（決まり 2）も付いてくる。ただし Map・record の List の欄が無いので、RPG の持ち物（C2 の `items`）がそのままでは書けない。

## 6. 決まりとの整合（依頼の 5）

- 配る AGENTS に足さない・テンプレを触らない・layers.json の例外なし・Mod 名を変えない: 計画は守っている。
- 担当に templates/rpg-starter を読ませない: §1.1 の B の写し方（rpg-starter を読んだ）は事実として良いが、**§5 の依頼文に「templates/rpg-starter・sound-novel-starter の Saves.flix を開かない（参考は plans/plugin-save.md の要約だけ）」を明記する**。今は書いていない。
- plans/plugin.md #16 の行（SaveManager・Persistence へ渡す案）は、人の了承後に「Plugin.Save（SaveFormat の wrap/decodeText の上・Output は FileWrite のまま）」へ 1 行直す、を §5 の S4 に入れる。

## 7. 人へ聞く点

1. `JsonCodec` に `encodeInt/Float/String/Bool/Object` の 5 本を足してよいか（engine 拡張・汎用。S1 の前に要る）。
2. 道を `SaveManager.slotPath` に揃え、形式の名前と分けてよいか。
3. 測る engine を C1・C2 と同じ worktree の版＋plugins/save にしてよいか（main ではなく）。
