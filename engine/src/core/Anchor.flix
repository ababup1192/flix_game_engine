/// Anchor — 親の枠の中で子をどこに置くか（左上・中央・全面など）を、決まった型で選ぶ。
/// 座標を数値で細かく指定せず「どの位置か」を名前で選べるので、画面サイズが変わっても寄せ方が保たれる。
/// 利用例: ボタンを親の中央に置く / パネルを親いっぱいに広げる / ラベルを右下に置く。
///
/// 配置の決め方 (`applyAnchor`):
///   - 全面系 (FullRect): 子は親の枠いっぱい（margin で内側に詰められる）
///   - 位置系 (TopLeft, Center など): 子の大きさはそのまま、置く位置だけを選んだ寄せに合わせる

pub enum Anchor with Eq, ToString {
    /// 左上。デフォルト
    case TopLeft
    /// 上中央
    case TopCenter
    /// 右上
    case TopRight
    /// 左中央
    case LeftCenter
    /// 中央
    case Center
    /// 右中央
    case RightCenter
    /// 左下
    case BottomLeft
    /// 下中央
    case BottomCenter
    /// 右下
    case BottomRight
    /// 親 rect 全面 (margin で inset 可)
    case FullRect
}

pub mod Anchor {
}
