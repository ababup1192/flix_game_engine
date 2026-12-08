
## nextcms の調べ

対象: https://github.com/ababup1192/nextcms（浅く clone: /private/tmp/claude-501/s/197625301162/scratchpad/nextcms）。コードは実行していない。

1. 技術構成
- **Next.js ではない**。Flix + PostgreSQL の headless CMS で、管理画面は **Elm 0.19 + Vite 8**（`admin-ui/`）。React は GraphiQL 用だけ。
- TipTap v3（core / pm / starter-kit ^3.35、extension-link・list・table・underline・code・blockquote・code-block-lowlight・bubble-menu）。lowlight / katex / mermaid。
- 状態管理は無し（Elm の Model が正）。エディタは `<tiptap-editor>` という **Custom Element** で、素の TS（React の NodeView ではない）。

2. 独自の Node / Mark / Extension（`admin-ui/web/`）
- `tiptap-editor.ts`（2558 行）: custom element 本体。Passthrough（未対応 node を保持）・HeadingId・Suggestions を同居。
- `image-node.ts`: image > imageItem（assetId で持ち URL は Elm が `assets` 属性で id→URL を渡す `AssetStore`）、NodeView、キャプションは node の中身。
- `link-card-node.ts` / `embed-node.ts` / `url-cards.ts`: URL だけ doc に持ち、OGP は `CardStore`（url→OGP）で別持ち。NodeView は DOM を直に組む。YouTube 等は URL パターンで embed 判定。
- `math.ts`: math Mark（インライン、KaTeX）と mathBlock Node。カーソルが乗ると TeX に戻る。
- `callout-node` / `details-node` / `quote-node`（出典付き）/ `code-block`（lowlight・mermaid）/ `text-marks`（上付き・下付き・蛍光）/ `markdown-rules`（InputRule 追加）/ `block-menu`（空段落の「+」と `/` で開く一覧、`keys` で絞り込み）/ `block-drag` / `block-edges` / `read-only-guard`。
- **suggestion/mention の拡張は無い**（`@tiptap/suggestion` 不使用）。`suggestions.ts` は「AI が出した差分の提案を承認/却下する」仕組みで、補完ではない。補完に近いのは `block-menu.ts` の `/` 一覧のみ（自前の popover）。
- インラインの部品: 文中は math Mark だけ。リンクは entryId 属性付きの Link（乗せるとツールチップ）。React NodeView は無い。
- 画像プレビュー: asset URL を `<img>` に張る NodeView（読み込み失敗は `asset-thumb.ts`、トリミングは `focal-crop*.ts`）。

3. 保存・変換
- 保存は **ProseMirror の doc JSON**（`doc` 属性で Elm へ、`docchange` イベントで戻す）。
- 書き出しの Markdown / HTML / 平文は **サーバ側（Flix）**: `src/cms/rules/Markdown.flix`（doc↔Markdown の往復）、`RichText.flix`（検査・HTML）。方言は docs/architecture/richtext.md の表。画面側に Markdown 変換は無い。

4. サイドバー・プレビュー連携
- 編集とライブ同期するプレビューは **無い**。「プレビュー」はヘッダのボタンで `createPreviewToken` を作り公開サイトを別タブで開く方式（`src/Page/Editor/Preview.elm`）。API プレビューは右の引き出し（GraphiQL を iframe）。
- Elm↔TS は属性（doc, assets, linked, cards, readonly…）とイベント（docchange, linkopen, mediaupload, linkcardfetch…）だけ。TS は API を叩かない決め。

5. Yarn 台本エディタへの流用
- 流用しやすい: custom element + 属性/イベントの境界の作り、`/` 一覧（block-menu.ts）、InputRule（markdown-rules.ts）、Passthrough（未対応行を保持）、KaTeX 風の「カーソルで描画⇄ソース」切替（math.ts）、popover/bar 部品（ui.ts）、asset 参照を id で持ち URL は外から渡す形。
- 流用しにくい: Markdown の変換が Flix 側で TS に無い（.yarn の変換は自作）、補完（@mention 系）の実装が無い、画面は Elm 前提でプレビューが同期型でない、リッチテキスト（段落・マーク）前提で行指向の台本には構造が合わない（行ごとの Node + `<<command>>` の atom NodeView を自作する形になる）。

## 担当 B: エディタの試作品

- 置き場: 新しいリポジトリ `~/Desktop/novel-in-flix-ge/editor/`（engine には置かない。人の決め 12-08）。立て方は同 README.md。
- 骨組み: devbox(nodejs@22) + Vite 8 + vite-plugin-elm 4 + elm 0.19.1-6（npm の elm 0.19.3 だと elm.json の版と合わず落ちるので固定）+ TypeScript。ポート 5190。
- `<yarn-editor>`（web/yarn-editor.ts・yarn-doc.ts・yarn-suggest.ts）: 1 行 = 1 つの `line` node（字だけ。種類は字から毎回求め、Decoration で色を付ける）。
  往復は 1 字も変わらない。決め: CRLF は LF で持ち書き出しで戻す（混在は最初の改行にそろう）。属性 `doc`/`speakers`/`playing-line` に加え、`goto-line`（"行#連番"）を足した。
- vitest 20 件緑（yukidoke.yarn・scenario/test.yarn・境目の例・分類・補完の絞り込み）。
- サーバ（server/yarn-api.ts・Vite の middleware）: /api/config（gameUrl・yarnFiles を足した）・/api/yarn・/api/vocab（speakers.from の doc の keys を引いて [{id,label}]）。保存の後に `bin/fge yarn build`（GAME_DIR で）。
- ブラウザで確認: 頁が出る・色分け・話し手と `<<` の補完・自動保存 → 反映済み → iframe の src が `?talk=Start&line=18&r=3` に替わる（偽の fge で確認。本物の `yarn build` は流していない）。
- まだ: 一時停止・次の選択肢・速さ（Elm の Msg → 下の帯に「未接続」まで）・注釈の送り先・playing-line を送る側・編集モードの枠。iframe のクエリの形は `gameSrcOf`（src/Main.elm）1 か所。

## 担当 A: シナリオと web 版

置き場（人の決めで移動済み）: シナリオ `~/Desktop/novel-in-flix-ge/scenario/test.yarn`（3 ノード Start / Walk / Ending・39 行・話し手 chinatsu / minato）、ゲーム `~/Desktop/novel-in-flix-ge/game`（`bin/fge new novel-live-test --template sound-novel-starter` で作り、移した。絶対パスは残っていない）。

### 段 2: ゲーム
- `bin/fge new` は約 2 分（初回の依存の取得）。
- 台本を `assets/talk/test.yarn` へ差し替え（yukidoke.yarn は削除）。`assets/novel.story.json` の opening=Start・names（chinatsu/minato）・vars（trust/told）を書き換え、`assets/novel.shots.json` の node（全部 Start）と vars を直すまで `bin/fge yarn build assets/talk` は通らない（shots が古いノードを指して止まる）。今は build・check とも ok。
- **`project.json` の `web.embed`（assets/talk/dialogue.json）を外した**。テンプレは台本の木を wasm へ埋め込むので、そのままだと台本だけの差し替えが効かない。

### 段 3: 書き出し
- ゲームの `bin/fge` は ~/.flix_ge/engines/0.129.0 を見て engine_full_web が無く止まる。**engine 側の `bin/fge export-web <ゲーム> --telemetry`** で通る（出力 `<ゲーム>/build/web-telemetry`）。
- 時間: 1 回目 1:51・embed を外した 2 回目 1:35（M 系 Mac・初回含む）。

### 段 4: 確かめた結果（Claude のブラウザ pane + `bin/fge web-serve` で実測）
a. `?talk=Walk&line=21` → 状態は `talk=Walk line=assets/talk/test.yarn:21`。line は **.yarn ファイルの行番号**（ノードの中の番号ではない）。その行がノードの中の文なら その行まで進めて出した所、行がノードの外・文でない行（例 15）ならノードの頭（20）へ。`&at=<前の文のハッシュ>` は行がずれた時の探し直し（省略可）。`$名前=値` で変数を決められる。`?edit.<行>=<後の文>&was.<行>=<ハッシュ>` で 1 台詞だけ直して遊ぶ口もある（ScriptEdits）。
b. **embed を外せば、作り直さず `build/web-telemetry/assets/assets/talk/dialogue.json`（二重の assets/ に注意）を差し替えて頁を読み直すだけで反映される**（実測: 台詞に印を入れて反映を確認）。dialogue.json は bundle.json の files にあり fetch で読む。web-serve は `Cache-Control: no-store`。telemetry の書き出しは Service Worker を切る。出す版（SW あり）では `?v=<版>` の同じ URL が SW のキャッシュに残るので、差し替えは telemetry 版か別の配り方に限る。木の作り直しは `bin/fge yarn build assets/talk`（約 1 秒）。
   - 注意: フォント（`assets/ShipporiMincho-Regular.subset.ttf` は字を絞った subset）に無い字は出ない（「差」「済」が抜けた）。エディタの試し書きは既存の台本の字に寄せるか、フォントを替える。
   - 注意: 木に無いノードを `?talk=` に渡すと、断って先頭の始まり（console.error 1 行）。
c. `--telemetry` の頁は fge-telemetry.js が **同じ origin の `/command` を 200ms ごとにポーリング**し、命令 `{id, op:"rd", raw:"GET /state"}` を受けて wasm の RemoteDebug（pollPage → handleRemote）で捌き、結果を `/telemetry` へ POST する。つまり **口は web-serve（Go の受け手）経由で、頁の JS に postMessage の受け口は無い**。`bin/fge web-serve push --wait 30 '{"op":"rd","raw":"GET /state"}'` で実測できた（`ok frame=… phase=Reading … talk=Walk line=…:21`）。親の頁から iframe へ直接 postMessage はできない。**足すなら**: engine_web/js/fge-telemetry.js に `window.addEventListener("message", …)` を足し、`{op:"rd", raw}` を `rdItem` へ入れて `reply` を `postMessage` で返す（数十行・エンジン側の相談が要る）。当面は エディタの Node サーバが web-serve の `/command`（`/command?…&sid=` へ push）を代理するか、`bin/fge web-serve push` を子プロセスで叩く。`POST /halt`・`GET /starts` は raw に同じ形で載る（未実測）。
- 頁の読み直し（`reload` 命令: `{op:"reload", query:"talk=Walk&line=21"}`）も web-serve の push で出せる（未実測）。親が iframe の src を変えて再読み込みする方が単純。

## 親: つないで動かした（12-08）
- 起動: web-serve 8765（`bin/fge web-serve ~/Desktop/novel-in-flix-ge/game/build/web-telemetry --port 8765`）＋ editor 5190（GAME_URL に `?fge=telemetry:<鍵>`）。
- 保存 → `yarn build assets/talk` → 書き出しの `assets/assets/talk/dialogue.json` へ写す → iframe 読み直し、で台詞が反映された（editor/server/yarn-api.ts に写しを足した）。
- 困り（人）: 読み直すたびに「タッチして開始」で止まる。
- 台詞の文だけの直しは読み直し不要の道がある: talk の始まりの `edit.<行>=<後の文>&was.<行>=<fnv1a(前の文)>`（ScriptEdits.applyArgs）。
  URL で渡すと効いた。web-serve push の rd（`POST /start?name=talk&talk=Start&line=6&edit.6=…&was.6=…`）は ok が返るのに当たらない。
  日本語の受け渡しか RemoteDebug の parseQuery の decodeValue（+ と %20 だけ）の所が怪しい【未解決】。
- 見つけた不具合: エディタで Cmd+Z が効かない（tiptap の History 拡張を入れていない）。
