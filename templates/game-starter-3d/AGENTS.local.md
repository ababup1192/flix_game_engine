# このゲーム固有の設計原則

（ここに、このゲームだけの原則を書く。共通の作法はエンジン側の AGENTS.core.md が
sync で AGENTS.md に入るので、重複して書かない。書いたらこのゲームのフォルダで
`make sync-agents` を打って AGENTS.md に反映する。）

例:
- 画面に文字を出さない。すべて絵と音で伝える。
- プレイヤーは死なない。失敗は時間の損だけで表す。

## 状態の置き場

- 場面の値は場面の enum（`World.Screen` の case の payload）の中に・Doc と描く元は `Res` に。World の一番上の欄に足していかない。

## このゲームの画風

- 画風 A: 昼の低ポリ（面ごとに明るさをずらした多角形・太陽の影・空と霞）。色は LookDoc（assets/mygame.look.json）。主役の flix くんは緑の体と生成りの帽子・手足で、背景より明るい色で分ける。
- やらない: 絵（PNG・glb）を貼って形を作らない（形はコードの多角形 `Shapes`）。ベタ 1 色の面を作らない（`Shapes` が面ごとに明るさをずらす）。PS1 風にしたい時は look の `psx` を true にする（画面の粗さだけが替わる）。
- 層: 空 → 地面と広場（段・坂・噴水・木・小物）→ 主人公（影つき）→ 霞。時間は瞬き・歩きの手足・表紙のカメラの回りで流す。

## 骨組みの形

- 表紙（`World.Screen.Title`）から Enter かクリックで遊び（`Play`）へ進む。主人公は `Play` の中にだけいる。
- 三人称。カメラは主人公の後ろを回る（`OrbitCamera`）。クリックでマウスを取り込んで見回し、Esc で放す。壁があればカメラは手前へ寄る。
- 歩きは engine の体（`CharacterBody3d.moveAndSlide`）。当たりは `Level` の箱（坂は傾けた箱）。見える形と当たりの箱は同じ表（`Level`）から作り、場所の名前と点は Doc（`mygame.places.json`）。
- 終了の確認（`World.Quit`・`Press`・`askQuit`・`e2e/quit.flow`）と、窓の文言は骨組みの一部。
