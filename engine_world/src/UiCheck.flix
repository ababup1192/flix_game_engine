// UiCheck — 画面の間違いを、描かずに確かめる。
// 利用例: Assert.assertEq(expected = Nil, UiCheck.issuesOf(cfg, screenOf(World.sample())))

pub mod UiCheck {

    use Ui.Key

    /// はみ出した向き。
    pub enum Axis with Eq, ToString {
        case Horizontal
        case Vertical
    }

    /// Overflow(部品, 向き, 量) = 箱から出た・DuplicateKey = 同じ鍵が 2 つ・MissingKey = 操作する部品に鍵が無い・
    /// UnboundedList = list の高さが決まらない・MissingGlyph(フォント名, 字) = フォントに無い字・
    /// ColumnMismatch(list の名前, 行) = 列の数の違い・EmptyArea = body の下が空いた割合・
    /// SmallTarget = 押す物が小さい・TightText = 字が面の縁に付く・MissingFont = テーマの書体が fonts に無い。
    /// TouchesFrame(字) = 枠の内側に収められない・Truncated(字) = 省略した・Shrunk(字, 倍率) = 下限より小さく縮めた・
    /// FontWithoutGlyphBoxes(書体) = 字の四角が無く行の箱で代える・UnusedOverflow(字) = はみ出す指定が要らない・
    /// UnknownRole(名前) = テーマに無い Custom の役割で、本文の字で出した・
    /// UnknownBox(名前) = Ui.card の名前が UiTheme.withBox に無く、既定の余白で置いた・
    /// UndeclaredFrame(面) = 枠の太さを宣言していない面を、枠 0 として置いた・Ignored(指定) = その置き方では効かない指定・
    /// SpanOutOfColumns(部品, 指定, 列の数) = またぐ数が列より多いか 0 以下で、丸めた・
    /// AspectConflict(部品) = 固定の幅と高さが比と合わないので内側に収めた・
    /// IgnoredPlacement(部品) = 親に合わない寄せの指定（row や column の子の anchor・stack や grid の子の alignSelf）。
    /// list の行で出る同じ種類の知らせは、最初の行の 1 件にまとめる。
    /// 鍵の無い部品は「column の 2 番目」のような道を Key.Name に入れる。
    pub enum UiIssue with Eq, ToString {
        case Overflow(Key, Axis, Float64)
        case DuplicateKey(Key)
        case MissingKey(String)
        case UnboundedList(String)
        case MissingGlyph(String, String)
        case ColumnMismatch(String, Int32)
        case EmptyArea(Float64)
        case SmallTarget(Key)
        case TightText(Key)
        case MissingFont(String)
        case TouchesFrame(String)
        case Truncated(String)
        case Shrunk(String, Float64)
        case FontWithoutGlyphBoxes(String)
        case UnusedOverflow(String)
        case UnknownRole(String)
        case UnknownBox(String)
        case UndeclaredFrame(String)
        case Ignored(String)
        case SpanOutOfColumns(Key, Int32, Int32)
        case AspectConflict(Key)
        case IgnoredPlacement(Key)
    }

    /// root を cfg の画面に並べた時の間違い。無ければ Nil。
    pub def issuesOf(cfg: Ui.Config, root: Ui.Node[msg]): List[UiIssue] =
        let (cached, _) = Ui.Internal.Reuse.cachedFor(cfg, root, None);
        cached#arranged#issues
}
