# novel-baseline 実装後レビュー（opus・読むだけ）

対象: `git diff main...novel-baseline`（A: engine_world・C: schema/Go/docs・E: portraits・F: message-page）。
点: **84 / 100**（engine_world の写しは元のゲームに忠実で、テストは全部 1 アサート・計画の場合をほぼ網羅。減点は計画の §4・§5 が無い事と、2 本のプラグインの形のずれ）。

## 直すべき物（優先順）

### 必須
1. **計画 §4（`POST /duck` の既定のルート）と §5（`Conversation.openAtWith`）がブランチに無い**（`refactor search openAtWith`・`ducked` が 0 件・App の差分なし）。
   担当 B・D を後回しにしたなら、計画か notes に「この版では入れない」と書き、ゲームを移す計画の前提から外す。入れるなら B → D の順で（D は main の plugins の未コミットの変更が入ってから）。
2. **`plugins/README.md` に `portraits` の行が無い**（`message-page` だけ足してある）。1 行足す。
3. **main の作業ツリーに `templates/*/project.schema.json` の未コミットの変更がある**。C の label の 2 本とぶつかるので、入れる時に親が突き合わせる。

### 任意（効く順）
4. **portraits と message-page の Json の読みの形をそろえる**。
   - `MessagePage.fromJson` は `Option`、`Portraits.markFromJson` は `Result[JsonError, _]` ＋ `markOr`。docs/error-handling.md（新しい口は Result・既定で続けたら 1 行言う）に合うのは portraits の形。message-page を `Result[JsonError, Page]` ＋ `pageOr` にする（conversation の `markFromJson` は Option だが既存の口なので触らない）。
   - `lineFromJson`・`styleFromJson` は `JsonCodec.stringOr/floatOr` で型違いを黙って既定に替える（mode の字の打ち間違いも黙って ADV）。「無い」は古い形として黙って良いが、「有るのに形が違う」は Err にする。
   - portraits の private な `stringOr`・`boolOr`・`intOr`・`stringsOr` は「無ければ既定・形違いは Err」の同じ形の 4 本。`JsonCodec.requireFloatOr` の兄弟が engine に無いための写し。engine に `requireStringOr` などを足すのは engine の拡張なので人と相談。足さないなら 2 本のプラグインで同じ書き方にする（今は portraits が厳しく、message-page がゆるい）。
5. **コマンドの表の口の形をそろえる**: message-page は `textParams` ＋ `textSpec(docPath, extra)`、portraits は `showParams`／`hideParams` だけ（usage で `YarnCommands.spec(…, List.append(…))` を手で組ませる）。portraits に `showSpec`／`hideSpec(docPath, extra)` を足すか、`textSpec` を消して両方 Params だけにする。
6. **`Portraits.withKnownNames` が Doc の知らない face・slot を黙って直す**（`testConfigRoundsAnUnknownDefaultFaceIntoFaces` がそれを固めている）。slot は `Map.keysOf` の先頭（名前の順）に寄せるので、どこに立つかが Doc から読めない。configOf で Err にするか、続けるなら `Log.fellBackThen` で 1 行言う。
7. **ゲームが `rectOf` を呼ぶのに要る Entry を引く口が無い**: `Placed` は figure と kind だけで、kind → `characters`／`props` の引き分けは private の `entryIn`。`entryOf(config, kind, name): Option[Entry]` を pub にするか、`Placed` に entry と slot を載せる。
8. `withSpeaker` は `Option[String]` を受けるが、conversation の `hooks#line` が渡すのは `Yarn.Line`（地の文は speaker が空文字）。呼び手が毎回「空文字なら None」を書くので、usage に 1 行足すか `withSpeakerOf(now, config, line)` を足す。
9. `YarnStorage.statusWordOf` は値の改行を逃がさない（元のゲームも同じ）。台本の字の変数に改行が入ると status 行が割れる。`%0A` を足す（エディタは %XX を戻すので読み手は直さずに済む）。
10. 計画 §1 の「Tape の頁の `l.cmd` と `rowsOf` のコマンドの字が同じ」は目で見ただけでテストに無い（impl-A の残り）。Go か Flix に 1 本足すと、エディタ側の書式が変わった時に止まる。
11. `hide all at=右` は at= を黙って捨てる（`Or.Word` の腕）。Err にするか doc に書く。`recordLine` と `<<text align=>>` のテストが無い（小さい）。

## 担当の変更の是非
- YarnPatch の鍵を `(String, Int32)` に: **是**（record は Order を持たず Map の鍵にならない。WhyNot も書いてある）。
- `isQuiet` を `isEdited` から分ける: **是**（解析と「印を出すか」の判断を分けた。ゲームは `isEdited and not isQuiet`。docs/live-device.md にこの組み方を 1 行書くとなお良い）。
- ADV は古い行から落とす（`latestFitting`）: **是**（元のゲームの動き・縦の画面で ADV も積む理由がある。1 行だけの fits の書き方を doc に書いたのも良い）。
- `withSpeaker` に config: **是**（Narration.Keep の判断が口の中に要る）。
- `targetOf` を pub: **是**（素材を先に待つ用途がゲームにある）。
- `hideCues` が知らない位置を Err: **是**（show と同じ厳しさ。無い位置で黙って何も消さないより良い）。
- `clear` が mode・style を残す: **是**（Page に mode が入った以上、残すのが自然）。
- template.html のコメントを足さない: **是**（mock.html との 1 行ずつの比べが落ちる。docs/live-device.md に書式を置いたので足りる）。
- `configOr`／`markOr` の fallback をテストしない: やむを得ない（stderr で落ちる流し方）。

## 層・命名・コメント
- engine_world にノベルの型（立ち絵・頁・窓）は入っていない。`banner` はエディタの道具の語だが解析だけで、描くのはゲーム。2 本のプラグインは `requires=[]` で conversation を知らず、口は RPG の会話・3D の会話でも使える形。
- 命名は動詞の表に合う（`textHashOf`・`fileRowsOf`・`makeFits`・`computeRows`・`isTwinShow`）。気になるのは `configOf(json): Result` が「xOf は Option」の表と少しずれる事だけ（計画で決めた名前・2 本でそろっているので直さなくて良い。直すなら `configFromJson`）。
- コメントは頭の説明・節の見出し・WhyNot だけ。How の行コメントは無い。テストは全部 1 テスト 1 アサート（5 ファイルを数えた）。
- 元のゲームとの突き合わせ: `ScriptEdits.applyArgs/applyFileArgs/editLine` → `YarnPatch` は字の上でほぼ同じ（banner を各ファイルに配る回り道が消えただけ）。`Starts.talk` の手順（fromArgs → startLineOf → sayLineBefore）は口で足りる。`YarnVars.apply` は `varsHandler` の `programOf`・`storageOf`・`withStorage` で足りる（効果 `Fs.FileRead` は `App.onRequest` の型に合わせた物）。
- エディタ（`live.ts` の `startRequest`）は `name=talk&talk=…&banner=off&line=…&$名前=…&edit.N[@file]=…&was.N[@file]=…&spk.N[@file]=…` を送り、spk は edit と同じ行にだけ付ける。`YarnPatch.fromArgs`（spk は当たった edit の行だけ・知らない鍵は見ない）と合う。status の語の期待の字も `live.test.ts` の `varsOfStatus`・`lineOfStatus` と合う。
