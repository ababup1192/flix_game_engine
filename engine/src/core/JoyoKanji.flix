// JoyoKanji — フォントアトラスにベイクする常用漢字 + UI 記号
//
// RenderFont.bakeFontAtlas が STBTruetype のベイクに渡すコードポイント列。
// 「フォント」ではなく「ベイク対象の文字集合」というメタデータなので、
// engine 側に String 定数として持たせ、各ゲーム（consumer）は気にしなくて済むようにする。
//
// 内訳:
//   - 常用漢字 2,140 字
//   - UI 記号（▼…△▲▽ 各種図形・矢印・通貨・♪♫♬ 等）
// 編集する場合はこのファイルだけ書き換えて engine を build-pkg + sync すれば
// 全ての example に反映される。

pub mod JoyoKanji {
}
