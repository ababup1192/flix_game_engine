// App.withUi の画面を 1 コマ進めて描く所。view・update と msg の型はこの中の closure が持つ。
// WhyNot: pub にしない — ゲームから組めると、入力と描きの順を通らない画面が作れる。

mod UiHost {

    use Ui.Internal.Arrange
    use Ui.Internal.Look
    use Ui.Internal.Motion
    use Ui.Internal.Press
    use Ui.Internal.Reuse
    use UiCheck.UiIssue

    /// 一番手前の層で選んでいる部品。
    pub type alias UiSelection = { focus = UiFocusNav.Focus[Ui.Key], index = Int32, row = Option[(String, Int32)] }

    /// withUi の画面が持ち回す物。layer = 一番手前の modal の鍵（無ければ None）・saved = 下の層へ戻った時に戻す選び・
    /// scroll = 一覧の名前ごとの位置・sounds = そのコマに鳴らす音の名前。
    pub type alias UiSession = {
        selection = UiSelection, layer = Option[Ui.Key], saved = List[(Option[Ui.Key], UiSelection)],
        scroll = Map[Ui.Key, Float64], sounds = List[String],
        // 最後に並べた時の、cursor の下の鍵（Frame#uiUnderCursor へ写す）。並べないコマは前の値を使う。
        under = List[Ui.Key],
        // 画面を続けて描いている時の実時間の秒。None = 静止画（動きは終わった形で描く）。
        time = Option[Float64],
        // World を読み込んだり巻き戻したりするたびに替わる番号（替わったコマは動きを終わった形にする）。
        cut = Int32,
        // 動画の描き出しだけが付けるコマの番号（先に決めた動きを引く）。
        frame = Option[Int32]
    }

    /// UI が 1 コマの入力から読む欄。
    pub type alias Input = {
        cursor = Vec2.Vec2, down = Set[GameEngine.Key], justPressed = Set[GameEngine.Key],
        mouseButtons = Set[GameEngine.MouseButton], mouseClickedButtons = Set[GameEngine.MouseButton],
        mouseClicked = Bool, mouseMoved = Bool, viewport = Vec2.Vec2, sizeClass = Display.SizeClass
    }

    /// UI を描く時に読む欄。
    pub type alias Ctx = {
        atlas = FontAtlas, fontOf = String -> FontAtlas, visible = Rect2.Rect2, display = Display.Display,
        warnOnce = WarnSink.WarnSink
    }

    pub type alias Fns[w: Type, ef: Eff] = {
        // 最初のコマの前に 1 回呼ぶ。書き出した字の幅の表があれば（ブラウザ版）控える。
        prepare = Unit -> Unit \ Fs.FileRead + IO,
        input = (UiTheme.Theme, Input, UiSession, w) -> Turn[w, ef] \ ef,
        draw = (UiTheme.Theme, Ctx, UiSession, w) -> List[Render.PlacedItem] \ ef,
        atlasNames = UiTheme.Theme -> List[String],
        // コマの順に動きを決めて控える（描く順がコマの順でない動画の描き出しが先に呼ぶ）。
        record = (Vec2.Vec2, Display.SizeClass, List[(UiTheme.Theme, UiSession, w, Bool)]) -> Unit \ ef + IO,
        // テーマを指定しないゲームの見た目。毎コマ組まないよう画面と一緒に持つ。
        development = UiTheme.Theme,
        // 鍵の部品の今の並びの中心（flow の ui:名前 が引く）。Err はいま並んでいる鍵。
        centerOf = (UiTheme.Theme, Vec2.Vec2, UiSession, w, Ui.Key) -> Result[List[Ui.Key], Vec2.Vec2] \ ef,
        // 鍵の付いた部品の今の並びの矩形（カタログが部品の枠に使う）。
        rectsOf = (UiTheme.Theme, Ctx, UiSession, w) -> List[(Ui.Key, Rect2.Rect2)] \ ef
    }

    /// 1 コマの入力の答え。under = cursor の下の鍵・usedKeys と isClickUsed = UI が取った入力・apply = 押された msg を update へ通す。
    // WhyNot: update まで中で流さない — 終了の判定は World を進める前に、抜いた後の入力だけを要る。
    pub type alias Turn[w: Type, ef: Eff] = {
        session = UiSession, under = List[Ui.Key], usedKeys = List[GameEngine.Key], isClickUsed = Bool, apply = Unit -> w \ ef
    }

    pub enum Screen[w: Type, ef: Eff](Fns[w, ef])

    /// 前に並べた結果と、読んだ書体。World から毎回作り直せる物だけを置く。
    /// motion = 直前に描いたコマの動きの記録・recorded = 先に順に決めた動き（コマの番号ごと）。
    type alias Memo[msg] = {
        cache = Option[Reuse.Cached], fonts = Option[(List[String], Loaded)], motion = Option[Motion.State[msg]],
        // 番号 recordedFrom から順の、控えた動き。
        recorded = Vector[Motion.Plan[msg]], recordedFrom = Int32,
        exported = Export
    }

    /// 書き出しに入っていた project.json と、fonts[] の順の（道, 字の幅の表）。
    type alias Exported = { json = String, metrics = List[(String, Vector[Int8])] }

    /// 起動の時に Fs.FileRead で見えた、書き出しの字の幅の表。
    enum Export {
        // project.json が見えない（engine の試験）か、prepare をまだ呼んでいない
        case Unseen
        // project.json はあるが表が揃わない（デスクトップと、表を入れ忘れた書き出し）
        case NoMetrics(String)
        case Ready(Exported)
    }

    /// aliases = テーマの名前と違う名前の atlas で描く物（開発用の見た目で fonts[] に無い名前）。
    type alias Loaded = { fonts = UiFonts.Fonts, aliases = Map[String, String] }

    pub def freshSelection(): UiSelection =
        { focus = UiFocusNav.empty(), index = -1, row = None }

    pub def freshSession(): UiSession =
        { selection = freshSelection(), layer = None, saved = Nil, scroll = Map.empty(), sounds = Nil, under = Nil, time = None, cut = 0, frame = None }

    pub def themeOf(f: Option[w -> UiTheme.Theme \ ef], screen: Fns[w, ef], world: w): UiTheme.Theme \ ef = match f {
        case Some(theme) => theme(world)
        case None => screen#development
    }

    pub def make(view: w -> Ui.Node[msg] \ ef, update: (msg, w) -> w \ ef): Screen[w, ef] =
        let memo = unsafe IO { freshMemo() };
        Screen.Screen({
            prepare = () -> {
                let exported = loadExported();
                writeMemo(memo, { exported = exported | readMemo(memo) })
            },
            development = UiTheme.development(),
            input = (theme, frame, session, w) -> {
                let quiet = { sounds = Nil | session };
                let isReacting = isTouched(frame);
                if (not isReacting and not isPointing(frame))
                    { session = quiet, under = session#under, usedKeys = Nil, isClickUsed = false, apply = () -> checked_ecast(w) }
                else {
                    let root = Press.framed(view(w));
                    let laid = unsafe IO { layOut(memo, theme, session#scroll, frame#viewport, frame#sizeClass, root) };
                    let found = Press.collect(root, laid#cached#arranged, Look.partsOf(theme)#metrics);
                    let pointed = Press.pointedAt(frame#cursor, found#hits);
                    let turn =
                        if (isReacting) react(frame, Look.partsOf(theme)#sounds, found, session)
                        else { session = quiet, msg = None, usedKeys = Nil, usedClick = Option.nonEmpty(found#layer) };
                    let apply = () -> match turn#msg {
                        case Some(m) => update(m, w)
                        case None => checked_ecast(w)
                    };
                    let isClickUsed = turn#usedClick or (pointed#isBlocked and not Set.isEmpty(frame#mouseClickedButtons));
                    { session = { under = pointed#keys | turn#session }, under = pointed#keys,
                      usedKeys = turn#usedKeys, isClickUsed = isClickUsed, apply = apply }
                }
            },
            draw = (theme, ctx, session, w) -> {
                let root = Press.framed(view(w));
                let laid = unsafe IO { layOut(memo, theme, session#scroll, ctx#visible#size, ctx#display#sizeClass, root) };
                let arranged = laid#cached#arranged;
                let found = Press.collect(root, arranged, Look.partsOf(theme)#metrics);
                let settled = settle(found#layer, session);
                let focused = focusedIn(found, settled#selection) |> Option.map(t -> t#index);
                let aliases = laid#loaded#aliases;
                let shownCtx = if (Map.isEmpty(aliases)) ctx else aliased(aliases, ctx);
                let canvasOf = (art, _) -> WarnSink.warnThen(ctx#warnOnce,
                    "ui: Ui.canvas(${art}) は App.withUi の画面ではまだ描かない", Nil);
                let plan = match session#time {
                    case None => Motion.still()
                    case Some(now) => unsafe IO { planAt(memo, now, session, root, arranged) }
                };
                let items = Ui.Internal.Paint.itemsOf(shownCtx, { theme = theme, fonts = laid#loaded#fonts }, arranged, root,
                                                      canvasOf, focused, plan);
                WarnSink.warnKeyedAllThen(ctx#warnOnce, List.append(plan#warnings, warningsOf(arranged#issues)), items)
            },
            centerOf = (theme, size, session, w, key) -> {
                let root = Press.framed(view(w));
                let laid = unsafe IO { layOut(memo, theme, session#scroll, size, Display.SizeClass.Large, root) };
                let rects = keyedRects(laid#cached);
                match List.find(entry -> fst(entry) == key, rects) {
                    case Some((_, r)) => Ok(Vec2.add(r#position, Vec2.mul(r#size, 0.5)))
                    case None => Err(List.map(fst, rects))
                }
            },
            rectsOf = (theme, ctx, session, w) -> {
                let laid = unsafe IO { layOut(memo, theme, session#scroll, ctx#visible#size, ctx#display#sizeClass, Press.framed(view(w))) };
                keyedRects(laid#cached)
            },
            // WhyNot: record の IO を unsafe で隠さない — 返り値を使わないので、ゲームの ef が空だと呼び出しごと消される。
            record = (size, sizeClass, frames) -> {
                let (_, plans, first) = List.foldLeft((acc, frame) -> {
                    let (theme, session, w, isWanted) = frame;
                    let (state, done, start) = acc;
                    match (session#time, session#frame) {
                        case (Some(now), Some(number)) =>
                            let root = Press.framed(view(w));
                            let laid = unsafe IO { layOut(memo, theme, session#scroll, size, sizeClass, root) };
                            let (next, plan) = Motion.step(state, now, session#cut, root, laid#cached#arranged);
                            let kept = if (isWanted) plan else Motion.still();
                            (Some(next), kept :: done, if (List.isEmpty(done)) number else start)
                        case _ => (state, done, start)
                    }
                }, (None, Nil, 0), frames);
                writeMemo(memo, { recorded = List.toVector(List.reverse(plans)), recordedFrom = first | readMemo(memo) })
            },
            atlasNames = theme -> {
                let loaded = unsafe IO { loadedFor(memo, theme) };
                UiFonts.names(theme :: Nil) |> List.map(n -> Map.getWithDefault(n, n, loaded#aliases)) |> List.distinct
            }
        })

    // WhyNot: { fontOf = .. | ctx } を make の中に書かない — msg と w に多相な def の中では record の型が特殊化ごとに作り直される。
    def aliased(aliases: Map[String, String], ctx: Ctx): Ctx =
        let inner = ctx#fontOf;
        { fontOf = n -> inner(Map.getWithDefault(n, n, aliases)) | ctx }

    /// 鍵ごとに 1 つの知らせ。
    // WhyNot: 知らせの全部を字にしない — 字を省く部品が並ぶ画面で、毎コマ部品の数だけ字を組む。
    def warningsOf(issues: List[UiIssue]): List[(String, String)] =
        if (List.isEmpty(issues)) Nil
        else List.foldLeft((found, issue) -> {
            let key = keyOfIssue(issue);
            if (Map.memberOf(key, found)) found else Map.insert(key, issue, found)
        }, Map.empty(), issues) |> Map.toList |> List.map(entry -> (fst(entry), "ui layout: ${snd(entry)}"))

    /// 知らせを 1 回にまとめる鍵。量や本文は毎コマ変わるので入れない。
    def keyOfIssue(issue: UiIssue): String = "ui layout " + match issue {
        case UiIssue.Overflow(key, axis, _) => "overflow ${axis} ${key}"
        case UiIssue.DuplicateKey(key) => "duplicateKey ${key}"
        case UiIssue.MissingKey(path) => "missingKey ${path}"
        case UiIssue.UnboundedList(name) => "unboundedList ${name}"
        case UiIssue.MissingGlyph(font, glyph) => "missingGlyph ${font} ${glyph}"
        case UiIssue.ColumnMismatch(name, _) => "columnMismatch ${name}"
        case UiIssue.EmptyArea(_) => "emptyArea"
        case UiIssue.SmallTarget(key) => "smallTarget ${key}"
        case UiIssue.TightText(key) => "tightText ${key}"
        case UiIssue.MissingFont(font) => "missingFont ${font}"
        case UiIssue.TouchesFrame(_) => "touchesFrame"
        case UiIssue.Truncated(_) => "truncated"
        case UiIssue.Shrunk(_, _) => "shrunk"
        case UiIssue.FontWithoutGlyphBoxes(font) => "fontWithoutGlyphBoxes ${font}"
        case UiIssue.UnusedOverflow(_) => "unusedOverflow"
        case UiIssue.UnknownRole(name) => "unknownRole ${name}"
        case UiIssue.UnknownBox(name) => "unknownBox ${name}"
        case UiIssue.UndeclaredFrame(surface) => "undeclaredFrame ${surface}"
        case UiIssue.Ignored(what) => "ignored ${what}"
        case UiIssue.SpanOutOfColumns(key, _, _) => "span ${key}"
        case UiIssue.AspectConflict(k) => "aspect ${k}"
        case UiIssue.IgnoredPlacement(k) => "placement ${k}"
    }

    // WhyNot: 控えを World か StepState へ置かない — 並びと書体は World から毎回作り直せる物で、記録・巻き戻し・セーブに混ぜない。
    // WhyNot: 選びをここへ置かない — 描く側が、描く World と組でない最後の選びを読む。
    def freshMemo(): Ref[Memo[msg], Global] \ IO = unsafe { Read[Global], Write[Global] } as IO {
        Ref.fresh(Global, { cache = None, fonts = None, motion = None, recorded = Vector.empty(), recordedFrom = 0, exported = Export.Unseen })
    }

    def readMemo(memo: Ref[Memo[msg], Global]): Memo[msg] \ IO = unsafe { Read[Global] } as IO { Ref.get(memo) }

    def writeMemo(memo: Ref[Memo[msg], Global], v: Memo[msg]): Unit \ IO = unsafe { Write[Global] } as IO { Ref.put(v, memo) }

    /// 鍵の付いた部品と、今の並びの矩形。
    def keyedRects(cached: Reuse.Cached): List[(Ui.Key, Rect2.Rect2)] = Map.toList(cached#arranged#rects)

    def layOut(memo: Ref[Memo[msg], Global], theme: UiTheme.Theme, scroll: Map[Ui.Key, Float64], size: Vec2.Vec2,
               sizeClass: Display.SizeClass, root: Ui.Node[msg]): { cached = Reuse.Cached, loaded = Loaded } \ IO =
        let loaded = loadedFor(memo, theme);
        let m = readMemo(memo);
        let cfg = Ui.config(theme, loaded#fonts, { size = size, sizeClass = sizeClass });
        let (cached, _) = Reuse.laidFor(Reuse.inputsOf(cfg, scroll), loaded#fonts, root, m#cache);
        writeMemo(memo, { cache = Some(cached) | m });
        { cached = cached, loaded = loaded }

    /// 時刻 now のコマの動き。先に控えた時刻はそれを返し、無ければ直前のコマから 1 コマ進める。
    def planAt(memo: Ref[Memo[msg], Global], now: Float64, session: UiSession, root: Ui.Node[msg],
               arranged: Ui.Internal.Arrange.Arranged): Motion.Plan[msg] \ IO =
        let m = readMemo(memo);
        match session#frame {
            // 番号のあるコマは動画の描き出し: 先に順に決めてある（控えに無ければ動きの無いコマ）。
            case Some(number) =>
                let at = number - m#recordedFrom;
                if (at >= 0 and at < Vector.length(m#recorded)) Vector.get(at, m#recorded) else Motion.still()
            case None =>
                let (state, plan) = Motion.step(m#motion, now, session#cut, root, arranged);
                writeMemo(memo, { motion = Some(state) | m });
                plan
        }

    /// テーマの使う名前の書体。前と同じ名前なら読み直さない。
    def loadedFor(memo: Ref[Memo[msg], Global], theme: UiTheme.Theme): Loaded \ IO =
        let m = readMemo(memo);
        let names = UiFonts.names(theme :: Nil);
        match m#fonts {
            case Some((had, loaded)) if had == names => loaded
            case _ =>
                let loaded = match m#exported {
                    case Export.Ready(exported) => withExported(exported, () -> loadFonts(theme, names))
                    case Export.NoMetrics(why) => loadFromDisk(theme, names, why)
                    case Export.Unseen => run { loadFonts(theme, names) } with Fs.FileRead.runWithIO
                };
                writeMemo(memo, { fonts = Some((names, loaded)) | m });
                loaded
        }

    /// 書き出しの表が揃わない時（why）に、TTF から測る。
    /// ディスクに project.json が無いのに起動の時は見えたならブラウザ版で、TTF も無いので知らせて仮の表にする。
    def loadFromDisk(theme: UiTheme.Theme, names: List[String], why: String): Loaded \ IO = run {
        if (isThere("project.json")) loadFonts(theme, names)
        else Log.fellBackThen("ui", "画面の字の幅", "1 em の仮の字幅", "${why}（bin/fge export-web で書き出し直す）", standIn(names))
    } with Fs.FileRead.runWithIO

    /// project.json と、fonts[] の全部の font-atlas/<名前>.fontmetrics を読む。
    // WhyNot: テーマの使う名前だけに絞らない — 遊んでいる途中でテーマが替わる時は、もう Fs.FileRead を通れない。
    def loadExported(): Export \ Fs.FileRead = match (Fs.FileRead.read("project.json"), ProjectLoader.loadProject(".")) {
        case (Ok(json), Ok(loaded)) =>
            let files = loaded#config#fontManifest
                |> List.map(f -> "font-atlas/${f#name}.fontmetrics")
                |> Result.traverse(path -> Fs.FileRead.readBytes(path) |> Result.map(bytes -> (path, bytes)) |> Result.mapErr(_ -> path));
            match files {
                case Ok(read) => Export.Ready({ json = json, metrics = read })
                case Err(path) => Export.NoMetrics("${path} が無い")
            }
        case _ => Export.Unseen
    }

    def withExported(exported: Exported, f: Unit -> a \ ef): a \ ef - Fs.FileRead =
        let missing = path -> IoError.IoError(IoError.ErrorKind.NotFound, path);
        let text = path -> if (String.endsWith({suffix = "project.json"}, path)) Ok(exported#json) else Err(missing(path));
        run f() with handler Fs.FileRead {
            def read(path, k)      = k(text(path))
            def readLines(path, k) = k(Result.map(TextSplit.lines, text(path)))
            def readBytes(path, k) =
                // 開発用の見た目は fonts[] に無い名前で頼む。その名前の表は無いので先頭の書体の表を返す（loadFonts の aliases と同じ書体）。
                let found = match List.find(row -> fst(row) == path, exported#metrics) {
                    case None => List.head(exported#metrics)
                    case row => row
                };
                k(if (String.endsWith({suffix = ".fontmetrics"}, path)) Option.map(snd, found) |> Option.toOk(missing(path)) else Err(missing(path)))
        }

    def isThere(path: String): Bool \ Fs.FileRead = match Fs.FileRead.read(path) {
        case Err(IoError.IoError(IoError.ErrorKind.NotFound, _)) => false
        case _ => true
    }

    def standIn(names: List[String]): Loaded = { fonts = UiFonts.fixedEm(names), aliases = Map.empty() }

    /// project.json の fonts[] から作る。project.json が読めない所（engine の試験）は 1 em の仮の表。
    /// テーマの使う名前が fonts[] に無ければ起動を止める。テーマを指定しない開発用の見た目は先頭の書体を使う。
    def loadFonts(theme: UiTheme.Theme, names: List[String]): Loaded \ Fs.FileRead + IO =
        if (not isThere("project.json")) standIn(names)
        else match ProjectLoader.loadProject(".") {
            case Err(why) => Log.fellBackThen("ui", "project.json の fonts", "1 em の仮の字幅", why, standIn(names))
            case Ok(loaded) => match loaded#config#fontManifest {
                case Nil => standIn(names)
                case first :: rest =>
                    let manifest = first :: rest;
                    let isDevelopment = Look.partsOf(theme)#isDevelopment;
                    let isListed = name -> List.exists(f -> f#name == name, manifest);
                    let paths = List.filterMap(name -> match List.find(f -> f#name == name, manifest) {
                        case Some(f) => Some((name, f#path))
                        case None => if (isDevelopment) Some((name, first#path)) else None
                    }, names);
                    let aliases =
                        if (isDevelopment) names |> List.filter(n -> not isListed(n)) |> List.foldLeft((acc, n) -> Map.insert(n, first#name, acc), Map.empty())
                        else Map.empty();
                    { fonts = UiFonts.loadOrBug(theme :: Nil, paths), aliases = aliases }
            }
        }

    def justPressed(key: GameEngine.Key, frame: Input): Bool = Set.memberOf(key, frame#justPressed)

    def isDown(key: GameEngine.Key, frame: Input): Bool = Set.memberOf(key, frame#down)

    /// 入力を読む必要があるコマか（押下も移動も無いコマは、並べも view も呼ばない）。
    def isTouched(frame: Input): Bool =
        frame#mouseClicked or frame#mouseMoved or
        List.exists(k -> justPressed(k, frame), navKeys())

    /// ボタンを押した・押し続けているコマか（指の下の部品を引き直す。react は呼ばないことがある）。
    def isPointing(frame: Input): Bool =
        not Set.isEmpty(frame#mouseClickedButtons) or not Set.isEmpty(frame#mouseButtons)

    def navKeys(): List[GameEngine.Key] =
        GameEngine.Key.Up :: GameEngine.Key.Down :: GameEngine.Key.Left :: GameEngine.Key.Right :: GameEngine.Key.Tab ::
        List.append(confirmKeys(), cancelKeys())

    def confirmKeys(): List[GameEngine.Key] =
        GameEngine.Key.Enter :: GameEngine.Key.NumpadEnter :: GameEngine.Key.Space :: GameEngine.Key.Z :: Nil

    def cancelKeys(): List[GameEngine.Key] =
        GameEngine.Key.Escape :: GameEngine.Key.X :: GameEngine.Key.Backspace :: Nil

    /// 一番手前の modal が替わった時の選び。上の層へは初めから、下の層へ戻る時は元の選びにする。
    pub def settle(layer: Option[Ui.Key], session: UiSession): UiSession =
        if (layer == session#layer) session
        else match below(layer, session#saved) {
            case Some((selection, saved)) => { selection = selection, layer = layer, saved = saved | session }
            case None =>
                { selection = freshSelection(), layer = layer, saved = (session#layer, session#selection) :: session#saved | session }
        }

    /// saved の中の layer の選びと、それより下の層の列。
    def below(layer: Option[Ui.Key], saved: List[(Option[Ui.Key], UiSelection)]): Option[(UiSelection, List[(Option[Ui.Key], UiSelection)])] =
        match saved {
            case Nil => None
            case (had, selection) :: rest => if (had == layer) Some((selection, rest)) else below(layer, rest)
        }

    /// 選ばれている部品。前の鍵の部品が無ければ、一覧の行なら同じ番号か前の行、ほかは initialFocus の部品。
    def focusedIn(found: Press.Found[msg], selection: UiSelection): Option[Press.Target[msg]] =
        let byKey = selection#focus#key |> Option.flatMap(k -> {
            let same = List.filter(t -> t#key == k, found#targets);
            match List.find(t -> t#index == selection#index, same) {
                case Some(t) => Some(t)
                case None => List.head(same)
            }
        });
        match byKey {
            case Some(t) => Some(t)
            case None => match selection#row |> Option.flatMap(row -> inRow(found#targets, row)) {
                case Some(t) => Some(t)
                case None => List.find(t -> t#isInitial, found#targets)
            }
        }

    /// 一覧の wanted 行目の先頭の部品。その行が無ければ、手前で一番近い行（それも無ければ一番上の行）。
    def inRow(targets: List[Press.Target[msg]], wanted: (String, Int32)): Option[Press.Target[msg]] =
        let (list, at) = wanted;
        let rows = List.filterMap(t -> t#row |> Option.filter(r -> r#list == list) |> Option.map(r -> (r#at, t)), targets);
        let before = List.foldLeft((best, entry) -> {
            let (i, t) = entry;
            match best {
                case Some((had, _)) if had >= i => best
                case _ => if (i <= at) Some((i, t)) else best
            }
        }, None, rows);
        match before {
            case Some((_, t)) => Some(t)
            case None => List.head(rows) |> Option.map(snd)
        }

    def stepOf(frame: Input): (Int32, Int32) =
        let down = k -> justPressed(k, frame);
        let axis = (minus, plus) -> if (down(minus)) -1 else if (down(plus)) 1 else 0;
        (axis(GameEngine.Key.Left, GameEngine.Key.Right), axis(GameEngine.Key.Up, GameEngine.Key.Down))

    def tabOf(frame: Input): Int32 =
        if (not justPressed(GameEngine.Key.Tab, frame)) 0
        else if (isDown(GameEngine.Key.LeftShift, frame) or isDown(GameEngine.Key.RightShift, frame)) -1
        else 1

    type alias Decision[msg] = {
        session = UiSession, msg = Option[msg], usedKeys = List[GameEngine.Key], usedClick = Bool
    }

    /// 1 コマの入力から次の選びと、update へ渡す msg（あれば）と、使ったキーとクリック。
    def react(frame: Input, sounds: Option[UiTheme.Sounds], found: Press.Found[msg],
              session: UiSession): Decision[msg] =
        let settled = settle(found#layer, session);
        let selection = settled#selection;
        let targets = found#targets;
        let before = focusedIn(found, selection);
        let start = match before {
            // initialFocus で乗った物はキーで置いた扱いにする（指の下を見直すと Enter の前に外れる）。
            case Some(t) =>
                if (selection#focus#key == Some(t#key)) { key = Some(t#index), byKey = selection#focus#byKey }
                else UiFocusNav.focusByKey(t#index)
            case None => { key = None, byKey = selection#focus#byKey }
        };
        let (dx, dy) = stepOf(frame);
        let scrolled = before |> Option.flatMap(t -> t#row) |> Option.flatMap(row -> scrollFor(dy, row, settled#scroll));
        let navTargets = List.map(t -> { key = t#index, rect = t#rect }, targets);
        let under = Option.map(t -> t#index, Press.hitOf(frame#cursor, targets));
        let next = match scrolled {
            case Some(_) => { key = None, byKey = true }
            case None =>
                // WhyNot: キーで置いた選びは何も無い所へのマウスの動きで外さない — パッドで遊ぶ人の選びが、机が揺れただけで消える。
                let isMoved = frame#mouseMoved and (not start#byKey or Option.nonEmpty(under));
                let navInput = { pointer = frame#cursor, pointerMoved = isMoved, step = (dx, dy), tab = tabOf(frame) };
                let moved = UiFocusNav.update(navInput, navTargets, start);
                // 指の下の物は、重なりと動きを見る Press.hitOf で決める。
                if (moved#byKey) moved else { key = under, byKey = false }
        };
        let at = i -> List.find(t -> t#index == i, targets);
        let clicked = if (frame#mouseClicked) under else None;
        let isConfirmed = List.exists(k -> justPressed(k, frame), confirmKeys());
        let pressed = match clicked {
            case Some(i) => at(i)
            case None => if (isConfirmed) Option.flatMap(at, next#key) else None
        };
        let cancelled =
            if (List.exists(k -> justPressed(k, frame), cancelKeys())) found#cancel else None;
        let soundOf = pick -> Option.map(pick, sounds) |> Option.toList;
        let moved = if (next#key != start#key and start#key != None) soundOf(s -> s#move) else Nil;
        let (msg, played) = match (pressed, cancelled) {
            case (Some(t), _) =>
                if (t#isEnabled) (Some(t#press), soundOf(s -> s#press)) else (None, soundOf(s -> s#blocked))
            case (None, Some(m)) => (Some(m), soundOf(s -> s#cancel))
            case (None, None) => (None, moved)
        };
        let focus = match clicked {
            case Some(i) => UiFocusNav.focusByPointer(i)
            case None => next
        };
        let chosen = match scrolled {
            case Some((row, _)) => { focus = { key = None, byKey = true }, index = -1, row = Some(row) }
            case None => selectionOf(Option.flatMap(at, focus#key), focus#byKey)
        };
        let scroll = match scrolled { case Some((_, moved2)) => moved2 case None => settled#scroll };
        let hasModal = Option.nonEmpty(found#layer);
        let isMoved = next#key != start#key or Option.nonEmpty(scrolled);
        let usedKeys =
            if (hasModal) navKeys()
            else List.flatten(
                (if (isConfirmed and Option.isEmpty(clicked) and Option.nonEmpty(pressed)) confirmKeys() else Nil) ::
                (if (isMoved and dx != 0) GameEngine.Key.Left :: GameEngine.Key.Right :: Nil else Nil) ::
                (if (isMoved and dy != 0) GameEngine.Key.Up :: GameEngine.Key.Down :: Nil else Nil) ::
                (if (isMoved and tabOf(frame) != 0) GameEngine.Key.Tab :: Nil else Nil) :: Nil);
        { session = { selection = chosen, scroll = scroll, sounds = played | settled }, msg = msg, usedKeys = usedKeys,
          usedClick = hasModal or Option.nonEmpty(clicked) }

    def selectionOf(target: Option[Press.Target[msg]], byKey: Bool): UiSelection =
        match target {
            case Some(t) =>
                { focus = { key = Some(t#key), byKey = byKey }, index = t#index, row = Option.map(r -> (r#list, r#at), t#row) }
            case None => { focus = { key = None, byKey = byKey }, index = -1, row = None }
        }

    /// 一覧の端の行から外へ矢印を押した時の、次の行と送った後の位置。
    def scrollFor(dy: Int32, row: Press.Row, scroll: Map[Ui.Key, Float64]): Option[((String, Int32), Map[Ui.Key, Float64])] =
        let list = Ui.Key.Name(row#list);
        let offset = Map.getWithDefault(list, 0.0, scroll);
        if (dy > 0 and row#isLastShown and row#at + 1 < row#count)
            Some(((row#list, row#at + 1), Map.insert(list, offset + row#pitch, scroll)))
        else if (dy < 0 and row#isFirstShown and row#at > 0)
            Some(((row#list, row#at - 1), Map.insert(list, Float64.max(0.0, offset - row#pitch), scroll)))
        else None
}
