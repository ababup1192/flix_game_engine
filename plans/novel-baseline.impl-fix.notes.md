# novel-baseline 直し — 引き継ぎメモ

レビュー plans/novel-baseline.review-impl.md の 2・4〜9・11 を直した（1・3 は親の判断・10 は下）。

- 2: plugins/README.md に portraits の行。
- 4: `MessagePage.fromJson` は `Result[JsonError, Page]`・`pageOr` を足した。無い欄は古い形として既定・有るのに形が違う欄（text・scale・rubies・source・mode・next・style）は Err。portraits の private な stringOr 等の写しは触らない（engine へ足すのは相談）。message-page にも同じ書き方の private な stringOr・intOr を持った。
- 5: portraits に `showSpec`・`hideSpec(docPath, extra)` を足し、message-page の `textSpec` と同じ形にした（textSpec を消すと外のゲームの呼びを壊し、Params だけにすると usage で表を手で組ませるため）。
- 6: `withKnownNames` は直すだけで続け、`configOr` が直した名前を `Log.fellBackThen` で 1 行言う。`configOf` は Result のまま黙って直す（pure で、テストが stderr を嫌うため）。直す物は `namesFixedBy(json)` で読めてテストできる。Err にはしなかった（Doc に slots を書かず cast だけ書くゲームが既定の slots へ寄せる使い方を壊すため）。
- 7: `entryOf(config, kind, name)` を pub（private の同名の Json 読みは `entryFromJson` へ）。旧 `entryIn` は無くなった。
- 8: plugin.json の usage に withSpeaker を Yarn.Line から呼ぶ形（空文字なら None）を 1 行。
- 9: `YarnStorage.statusWordOf` が改行・CR・タブを %0A・%0D・%09 に。エディタ live.ts の `varsOfStatus` は `decodeURIComponent` で戻すので読み手は直さず済む。その他の制御文字は未対応。
- 11: `hide all at=…` は Err。`recordLine`・`<<text align=>>`（正常と不正）のテストを足した。
- 10: テストは足さない。Tape の l.cmd と rowsOf の字の突き合わせは未テスト。

テスト: bench/dialogue_sample 209 件緑・make test-engine_world 2355 件緑・plugin check OK。写し（bench/dialogue_sample）は `plugin add --force` で更新。
手数: refactor 3 回（search・outline・show×2）。.flix への grep は 3 回（Portraits.flix の宣言行・使う所の確認。refactor を先に打たず字で探した）。
