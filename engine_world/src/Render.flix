// Render — 「何をどう見せたいか」だけ書いた Item を、描画部が食べられる形に変換する。
// スプライトもテキストも箱も円も多角形も、同じ { at = 置き場所, item = Item } の語彙で並べられる。
// 形の材料（箱・円・多角形の図形プリミティブ）は RawDraw。View では完成品の部品
// （PxSprite・Material・Scatter・shader.json 等）を使い、稀な属性（角丸・半透明・枠・縞）は
// パイプ修飾で重ねる。
// 注意: 置き場所は持たず呼び側が渡す。テキストの実寸計算は engine の純粋関数を使う。

pub mod Render {
    import java.lang.{Object => JObject}
    import java.util.IdentityHashMap

    // ── render component（位置を持たない・ノードでない）──

    /// 傾き（rotation）の単位は「回転数」— 1 周 = 1.0・正で時計回り。ラジアンへの変換は
    /// 描画命令を作る出口で 1 回だけ行う（rotated / ui.json の poly と同じ数え方）。
    /// 回す軸は種類ごとに 1 つ: Box と Sprite は自分の中心、Text は置き場所。
    /// 集まりを丸ごと傾けるときは turnedAll を使う（軸の違いはそこが吸収する）。
    pub enum Item {
        /// texture は handle 相当（String）。sourceRect は絵の中の切り出す矩形（テクスチャの px）で、
        /// 表示の大きさは「切り出した矩形の大きさ × scale」（None は絵の全体 × scale）。UV は射影が計算。
        /// 切り出しは絵の寸法を引く `drawWith(textureInfoOf)` の道でだけ描ける。寸法が引けない絵は
        /// 絵の全体 × scale で描かれ、Annotate の矩形（切り出し × scale）とだけ食い違う。
        /// （`region` は Flix 予約語。engine の Sprite.Sprite・UiWidget と同じ名前と意味）
        /// maskPolys は多角形の型抜き（空 = 抜かない。masked で付ける）。頂点は表示クアッドの
        /// ローカル座標（design px・原点 = クアッドの左上・回転前）— rotation・反転は
        /// クアッドと同じ変換が掛かるので、形は 1 回定義すれば回転は rotation に任せられる。
        /// squashY は回した後で中心を軸に画面の縦へ掛ける率（1.0 = つぶさない。squashedY で付ける）。
        case Sprite({ texture = String, tint = Color, alpha = Float64,
                      scale = Vec2.Vec2, rotation = Float64, centered = Bool,
                      flipH = Bool, flipV = Bool, sourceRect = Option[Rect2.Rect2], zIndex = Int32,
                      blend = DrawCmd.BlendMode, maskPolys = List[List[Vec2.Vec2]], squashY = Float64 })
        /// wrapWidth = Some(w) で、w (design px) を超える字を次の行へ折り返す。None は折らない。
        /// alpha は字の濃さ 0..1（fade / fadeAll が書く。1.0 = 不透明）。
        case Text({ text = String, fontAtlas = FontAtlas, fontSize = Float64, tint = Color,
                    alpha = Float64, rotation = Float64, zIndex = Int32, wrapWidth = Option[Float64] })
        case Box({ size = Vec2.Vec2, color = Color, alpha = Float64, rotation = Float64,
                   style = Option[GameEngine.BoxStyle], zIndex = Int32, blend = DrawCmd.BlendMode })
        /// 単色の単純多角形（自己交差しなければ凹でもよい。塗りは描画側が耳切りで三角形化）。
        /// 頂点は置き場所からの相対座標（draw が置き場所を全頂点に加算する）。
        /// grad = Some(色列) で頂点ごとの色になり面の中で滑らかに混ざる（gradPolygon / vgrad で作る。
        /// 扇割りのため凸の形で使う）。None = color 一色。
        /// triangles = Some(列) は割り方を読み込みの時に済ませた形（RawDraw.polygonWithTriangles）。
        /// texture = Some(絵と uv) は面に絵を貼る（texturedPolygon で作る。color は絵に掛ける色）。
        case Poly({ vertices = List[Vec2.Vec2], color = Color, alpha = Float64, zIndex = Int32,
                    blend = DrawCmd.BlendMode, grad = Option[List[DrawCmd.VertexTint]],
                    triangles = Option[Vector[Int32]], texture = Option[DrawCmd.PolyTexture] })
        /// rect（スクリーン空間・design px）で inner を切り抜く。入れ子は交差。
        /// App + withCamera 経路では中身にはカメラが掛かるが、clip 矩形は常にスクリーン固定 —
        /// PiP やパネル内スクロール用（world に追従する clip 矩形は v1 対象外）。
        case Clipped({ rect = Rect2.Rect2, inner = Item })
        /// 宣言シェーダーで矩形 rect を塗る面（水面など）。GL 経路では Platform.Draw2d.drawSurface が本物の
        /// シェーダーで描き、SoftRaster の描き出しは ShaderEval で画素ごとに塗る。代表色のベタ塗りに落ちるのは
        /// drawWith だけを通る道と F8 注釈。
        /// rect はスクリーン空間 px（uv=0..1 がこの矩形）、t は world#time（uTime に渡す）。
        /// mask = この面を切り抜く多角形の列（rect 左上からの相対座標）。空なら矩形そのまま。
        /// 非空なら GL でステンシルへ書き込んで「多角形の内側だけ」塗る（丸い池形など任意形に抜く）。
        /// alpha は面全体の濃さ（場の alpha に掛ける。1.0 = そのまま）。fade で変える。
        /// WhyNot: 濃さを Spec の場（Const）に書き込まない。Spec が変わるたびに GL のシェーダーを作り直す。
        /// params は Spec の Param（ShaderDoc.Field.Param）の値の表（withShaderParams で付ける。無い名前は 0）。
        case Shader({ rect = Rect2.Rect2, spec = ShaderDoc.Spec, t = Float64,
                      mask = List[List[Vec2.Vec2]], zIndex = Int32, blend = DrawCmd.BlendMode, alpha = Float64,
                      params = Map[String, Float64] })
        /// 3D の場面 1 つ（scene3d で置く）。位置は PlacedItem の at（左上・画面 px）、大きさは cmd#size。
        /// 2D の並びの中では cmd#zIndex の 1 点に入り、その中だけ深度で前後を決める。GL では Platform.Draw3d.drawScene3d の
        /// drawScene3d が描き、SoftRaster は softSceneOf の scenes で描く。3D を知らない道（drawWith だけの
        /// 描き出し）では場面の大きさの暗い矩形に落ちる。
        /// fade・blended・turned・tinted は効かない — 暗くするなら場面の上に幕を重ねる。
        // WhyNot: 三角形を 1 枚ずつ描き物にしない — 毎コマ数千件を組み、前後の並べ替えも CPU に残る。
        case Scene3d(Scene3d.Scene3dCmd)
        /// 同じ絵の群れ 1 つ（multiMesh2d で置く）。木の中では 1 枚の多角形と同じ扱い: 位置は PlacedItem の at を原点にした群れの中の位置で、
        /// 単体の turned・scaled は群れ全体を at を軸に回す・広げる（1 匹ずつ回す・大きくするのは MultiMesh2d の withRotations・withScales）。
        /// tint が Some なら 1 匹ごとの色を捨てて全部その色（tinted は Sprite と同じ差し替え）。alpha・blend は群れ全体の値。
        /// 重なり順は zIndex の 1 点・当たり判定は持たない。rounded・masked・squashedY・boxAsPoly・outline・outlineA・striped・checker・withShaderParams は効かない。
        case MultiMesh2d(Render.Internal.MultiMeshItem.Group)
    }

    /// 置き場所つきの描画物。View はこの列を組み、draw が描画命令へ変換する。
    pub type alias PlacedItem = { at = Vec2.Vec2, item = Item }

    // ── smart constructor（Drawable/BoxStyle をゲームから隠す）──

    def white(): Color = {r = 1.0, g = 1.0, b = 1.0}

    /// 全テクスチャ・等倍・中心原点のスプライト（最頻ケース）。反転が要るときは spriteFlipped。
    pub def sprite(texture: String, zIndex: Int32): Item =
        Item.Sprite({ texture = texture, tint = white(), alpha = 1.0,
                            scale = {x = 1.0, y = 1.0}, rotation = 0.0, centered = true,
                            flipH = false, flipV = false, sourceRect = None, zIndex = zIndex,
                            blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0 })

    /// 絵の一部 rect（テクスチャの px）を切り出した、等倍・左上原点のスプライト。表示の大きさは rect の大きさ。
    /// 倍率・反転・中心原点はパイプ修飾で後がけする。
    pub def spriteRegion(texture: String, rect: Rect2.Rect2, zIndex: Int32): Item =
        Item.Sprite({ texture = texture, tint = white(), alpha = 1.0,
                            scale = {x = 1.0, y = 1.0}, rotation = 0.0, centered = false,
                            flipH = false, flipV = false, sourceRect = Some(rect), zIndex = zIndex,
                            blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0 })

    /// 反転付きスプライト。同型の Bool 2 つは取り違えやすいので名前で渡す。
    pub def spriteFlipped(texture: String, zIndex: Int32,
                          flip: { flipH = Bool, flipV = Bool }): Item =
        Item.Sprite({ texture = texture, tint = white(), alpha = 1.0,
                            scale = {x = 1.0, y = 1.0}, rotation = 0.0, centered = true,
                            flipH = flip#flipH, flipV = flip#flipV, sourceRect = None, zIndex = zIndex,
                            blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0 })

    pub def text(content: String, fontAtlas: FontAtlas, fontSize: Float64, zIndex: Int32): Item =
        Item.Text({ text = content, fontAtlas = fontAtlas, fontSize = fontSize, tint = white(),
                    alpha = 1.0, rotation = 0.0, zIndex = zIndex, wrapWidth = None })

    /// 着色テキスト。disabled のグレー表示やカーソル色、見出しの強調色などに使う。
    pub def textTinted(content: String, fontAtlas: FontAtlas, fontSize: Float64, tint: Color, zIndex: Int32): Item =
        Item.Text({ text = content, fontAtlas = fontAtlas, fontSize = fontSize, tint = tint,
                    alpha = 1.0, rotation = 0.0, zIndex = zIndex, wrapWidth = None })

    /// 折り返し付きの着色テキスト。wrapWidth（design px）を超える字は次の行へ送られる。
    /// fontSize と wrapWidth は同じ Float64 で取り違えやすいのでレコードで名前渡しにする。
    pub def textWrapped(content: String, fontAtlas: FontAtlas,
                        look: { fontSize = Float64, wrapWidth = Float64, tint = Color, zIndex = Int32 }): Item =
        Item.Text({ text = content, fontAtlas = fontAtlas, fontSize = look#fontSize, tint = look#tint,
                    alpha = 1.0, rotation = 0.0, zIndex = look#zIndex, wrapWidth = Some(look#wrapWidth) })

    /// 中心 center に置いた、縁がふわっと消える円の列（ソフトな光の玉）。
    /// look#alpha は中心の濃さ 0..1、look#blend は重ね方（光り物は Add が定番）。
    /// 減衰は RadialGlow（グローの描き出し）と同じ smoothstep カーブに合わせてある —
    /// 生成したハロと絵の系統が揃う。テクスチャに頼らないのは、fx.json（閉形式
    /// パーティクル）が「アセット不要・どの描画部でも同じ絵」を守るため。
    pub def glowAt(center: Vec2.Vec2, radius: Float64, color: Color,
                   look: { alpha = Float64, blend = DrawCmd.BlendMode },
                   zIndex: Int32): List[PlacedItem] =
        if (radius <= 0.0 or look#alpha <= 0.0) Nil
        else {
            // 輪の数は半径に応じて増やす（1px 未満の輪は意味がないため半径 px を上限の目安に、
            // 大きな玉でも継ぎ目が見えない 24 で頭打ち・小さな粒でも形が保てる下限 4）。
            let rings = Int32.min(24, Int32.max(4, ceilI(radius)));
            let n = Int32.toFloat64(rings);
            // 外側の輪から順に「その輪まで重なった濃さ」が減衰カーブに乗るように積む。
            // 同色・同ブレンドの重なりは順序に依らないので、輪の並び順は見た目に影響しない。
            List.range(0, rings) |> List.filterMap(k -> {
                let kf = Int32.toFloat64(k);
                let ringRadius = radius * (1.0 - kf / n);
                // 輪 k が受け持つ範囲の中央の距離（0=中心, 1=縁）で目標の濃さを決める。
                let target = c -> look#alpha * Num.smoothFalloff(1.0 - (c + 0.5) / n);
                let before = if (k == 0) 0.0 else target(kf - 1.0);
                let goal = target(kf);
                // Add は足し算で濃さが積もる。Normal / Multiply は「上に重ねるほど
                // 残りの薄さが縮む」ので、差分を残り分で割って 1 枚ぶんの alpha に戻す。
                let ringAlpha = match look#blend {
                    case DrawCmd.BlendMode.Add => goal - before
                    case _                     =>
                        if (before >= 0.9999) 0.0 else (goal - before) / (1.0 - before)
                };
                if (ringAlpha <= 0.0) None
                else Some(ringAt(center, ringRadius, color, zIndex)
                    |> (placed -> { item = placed#item
                                        |> fade(ringAlpha)
                                        |> blended(look#blend) | placed }))
            })
        }

    /// glowAt が積む輪 1 枚（中心置きの単色円）。円の図形プリミティブは RawDraw の領分だが、
    /// 依存方向を RawDraw→Render の一方向に保つため、ここは自前で組む。
    def ringAt(center: Vec2.Vec2, radius: Float64, color: Color, zIndex: Int32): PlacedItem =
        { at = { x = center#x - radius, y = center#y - radius },
          item = Item.Box({ size = { x = radius * 2.0, y = radius * 2.0 }, color = color,
                            alpha = 1.0, rotation = 0.0, style = Some(solidStyle()),
                            zIndex = zIndex, blend = DrawCmd.BlendMode.Normal })
                 |> rounded(radius) }

    /// 切り上げの Int32（輪の数の見積もり用。非負前提）。
    def ceilI(x: Float64): Int32 =
        Float64.ceil(x) |> Float64.tryToInt32 |> Option.getWithDefault(16)

    /// 中心 at に置いた放射状の明かり 1 枚（松明・スポットライト・光だまり）。
    /// 組み込みの放射テクスチャ（RadialBuiltin）を Add で重ねるので、ゲーム側の
    /// アセット・配線は要らない。radius は見た目の半径 px、strength は中心の濃さ 0..1。
    /// glowAt（同心円の輪を積む）と違い 1 枚ものなので、大半径でも継ぎ目が出ず部品数も増えない。
    /// 定石: 光マップのレンダーターゲット（App.withPassPlan）へ Add で灯りを集め、それを
    /// blended(Multiply) で本編に掛けると「暗闇に灯りだけが浮かぶ」絵になる。
    pub def lightAt(spec: { at = Vec2.Vec2, radius = Float64, color = Color,
                            strength = Float64, z = Int32 }): PlacedItem =
        { at = spec#at,
          item = sprite(RadialBuiltin.lightName(), spec#z)
              |> tinted(spec#color)
              |> fade(spec#strength)
              |> scaled(builtinRadialScale(spec#radius))
              |> blended(DrawCmd.BlendMode.Add) }

    /// 中心 at に置いた放射状の翳り 1 枚（vignette・足元の影だまり・画面の隅を沈める）。
    /// lightAt の Multiply 版: 中心ほど暗く、縁は素通しで背景になじむ。
    /// strength は中心の暗さ 0..1（1 で中心が真っ黒）。暗くできるのは自分より
    /// 奥（小さい zIndex）だけ — 沈めたい物は z 未満に置くこと。
    pub def darkAt(spec: { at = Vec2.Vec2, radius = Float64, strength = Float64,
                           z = Int32 }): PlacedItem =
        { at = spec#at,
          item = sprite(RadialBuiltin.darkName(), spec#z)
              |> fade(spec#strength)
              |> scaled(builtinRadialScale(spec#radius))
              |> blended(DrawCmd.BlendMode.Multiply) }

    /// 「見た目半径 = radius」になる組み込み放射テクスチャの拡大率。
    /// 描画の四角の大きさは「テクスチャ実寸 × scale」なので、直径 2×radius から逆算する。
    def builtinRadialScale(radius: Float64): Float64 =
        radius * 2.0 / Int32.toFloat64(RadialBuiltin.size())

    /// 宣言シェーダーで矩形 rect を塗る面（PlacedItem）。at に rect の左上を入れる —
    /// 描画は at を置き場所に使うので、withCamera 下では at がカメラ変換を受けて面が追従する
    /// （カメラ無しなら at は rect#position のままで画面固定）。t は uTime に渡す秒（world#time など）。
    /// GL 経路では Platform.Draw2d.drawSurface が本物のシェーダーで描き、SoftRaster の描き出しは ShaderEval で画素ごとに塗る。
    pub def shaderFill(spec: ShaderDoc.Spec, rect: Rect2.Rect2, t: Float64, zIndex: Int32): PlacedItem =
        { at = rect#position,
          item = Item.Shader({ rect = rect, spec = spec, t = t, mask = Nil, zIndex = zIndex, alpha = 1.0,
                               blend = DrawCmd.BlendMode.Normal, params = Map.empty() }) }

    /// 3D の場面を at（左上・画面 px）に置く。大きさは cmd#size、重なり順は cmd#zIndex。
    /// withCamera の下では at がカメラの平行移動とズームを受ける（Shader 面と同じ決まり）。
    pub def scene3d(at: Vec2.Vec2, cmd: Scene3d.Scene3dCmd): PlacedItem =
        { at = at, item = Item.Scene3d(cmd) }

    /// 同じ絵の群れ mm を z に置く（at は (0, 0)・群れの中の位置がそのまま画面の位置）。1 匹ずつ Sprite を作る形より item の確保が要らない。
    /// 向かない物（1 匹ずつ選ぶ・足元の y で人と入り組む・当たり判定を持たせたい）は Sprite のまま。
    pub def multiMesh2d(mm: MultiMesh2d.MultiMesh2d, zIndex: Int32): PlacedItem =
        { at = Vec2.zero(), item = Item.MultiMesh2d(Render.Internal.MultiMeshItem.make(mm, zIndex)) }

    /// Shader 面に、Spec の Param（ShaderDoc.Field.Param）の値の表を付ける（Clipped の中の Shader 面にも効く。
    /// Shader 面でない物はそのまま）。前に付けた表に足す — 同じ名前は後の値。
    /// GL は uniform（uParamN）で渡し、描き出しは Spec の Param を値の Const に置き換えて評価する（shaderSurfaces）。
    /// 毎フレーム変わる数（ピントの位置・体力の割合）はここで渡す — Spec の Const に入れると実機は GLSL を作り直す。
    pub def withShaderParams(params: Map[String, Float64], placed: PlacedItem): PlacedItem =
        { item = withParamsItem(params, placed#item) | placed }

    def withParamsItem(params: Map[String, Float64], item: Item): Item =
        match item {
            case Item.Shader(s)  => Item.Shader({ params = Map.union(params, s#params) | s })
            case Item.Clipped(c) => Item.Clipped({ inner = withParamsItem(params, c#inner) | c })
            case Item.MultiMesh2d(_) => item
            case other           => other
        }

    /// World / Normal を読む面の Spec の名前（重複なし・知らせる物）。2D の面ではその値は 0 になる。
    // WhyNot: 表を純粋な let（SpecFacts.fresh()）で作って渡さない — 純粋な let は closure の中へ畳まれて、面ごとに空の表になりうる。効果のある freshIO を同じ塊の中で使う。
    pub def shadersReadingWorld3d(items: List[PlacedItem]): List[String] = unsafe IO {
        let table = Render.Internal.SpecFacts.freshIO();
        Render.Internal.SpecFacts.world3dReadersWith(table, items)
    }

    /// 面の Spec が読む Param のうち、面に値が渡されていない物の (Spec の名前, Param の名前)（重複なし・知らせる物）。
    /// 実機は App が z の知らせと同じ所で 1 回だけ知らせる。描き出しは呼び手がこれを呼べば同じ物を出せる。
    pub def missingShaderParams(items: List[PlacedItem]): List[(String, String)] = unsafe IO {
        let table = Render.Internal.SpecFacts.freshIO();
        Render.Internal.SpecFacts.missingParamsWith(table, items)
    }

    /// 1 回の呼び出しの中で、Spec から求める値を Spec 1 つ（同じ物）につき 1 度だけ求めるための表。
    /// 面がいくつあっても、作り置きの Spec を使い回していれば木を辿るのは Spec の数だけになる。
    /// WhyNot: Spec の中身を鍵にしない — 中身の比べ・ハッシュがそれだけで木を辿り、省きたい走査と同じだけ掛かる。
    /// App の毎コマの道は、コマをまたいで持ち回す Render.Internal.SpecFacts の表を使う（ここは 1 回きりの呼び出しの物）。
    def specTable(): IdentityHashMap[JObject, JObject] \ IO = new IdentityHashMap()

    /// table に spec の f の値があればそれを、無ければ f で求めて覚えてから返す（f は Spec から値を作るだけの関数）。
    def cachedBySpec(table: IdentityHashMap[JObject, JObject], f: ShaderDoc.Spec -> v, spec: ShaderDoc.Spec): v \ IO =
        let key: JObject = unchecked_cast(spec as JObject);
        if (table.containsKey(key)) unchecked_cast(table.get(key) as v)
        else {
            let value = f(spec);
            discard table.put(key, unchecked_cast(value as JObject));
            value
        }

    /// 宣言シェーダーで rect を塗り、maskPolys（ワールド座標の多角形の列）の内側だけに抜く面。
    /// 丸い池のような任意の形に水面を切り抜くのに使う（GL 経路がステンシルで抜く）。
    /// maskPolys は shaderFill と同じワールド座標で渡す — 内部で rect 左上からの相対に直して
    /// 持つので、withCamera の平行移動・ズームが rect と一緒に mask にも掛かる（形がずれない）。
    pub def shaderFillMasked(spec: ShaderDoc.Spec, rect: Rect2.Rect2,
                             maskPolys: List[List[Vec2.Vec2]], t: Float64, zIndex: Int32): PlacedItem =
        let rel = maskPolys |> List.map(poly ->
            poly |> List.map(v -> Vec2.sub(v, rect#position)));
        { at = rect#position,
          item = Item.Shader({ rect = rect, spec = spec, t = t, mask = rel, zIndex = zIndex, alpha = 1.0,
                               blend = DrawCmd.BlendMode.Normal, params = Map.empty() }) }

    /// pass（レンダーターゲット）を、全面でない面（横長のストリップなど）から等倍で読むための dy 場。
    /// 面の uv.v（0..1）を pass の縦の区間（design px の top / height）の texV へ写す。
    /// passH は pass 全体の高さ（design px。App の pass は design 解像度なので普通は画面の高さ）。
    /// flipV = true で上下鏡像（水面の映り込みなど）。
    /// Shift の dy は「読み先 texV − 面の v」の差分なので、写像 texV = (top + height×v)/passH
    /// を v の 1 次式にまとめた係数で返す — 呼び側が同じ導出を定数の手計算で持つと、
    /// ストリップの位置替えのたびに写像が割れるため。
    /// 例: Field.Shift({ dx = Field.Const(0.0), dy = Render.passStripDy(strip, passH, false),
    ///                   of = Field.Tex({ name = "screen", chan = chan }) })
    pub def passStripDy(strip: { top = Float64, height = Float64 }, passH: Float64, flipV: Bool): ShaderDoc.Field =
        let texVAt0 = if (flipV) (strip#top + strip#height) / passH else strip#top / passH;
        let texVSlope = if (flipV) -(strip#height) / passH else strip#height / passH;
        ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Add,
            a = ShaderDoc.Field.Const(texVAt0),
            b = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul,
                a = ShaderDoc.Field.Uv({ axis = ShaderDoc.Axis.V }),
                b = ShaderDoc.Field.Const(texVSlope - 1.0) }) })

    /// 頂点色つきの凸多角形。各頂点に色と濃さを与えると、面の中で滑らかに混ざる
    /// （空・水面・光の帯のグラデを 1 部品で描く — 1px の細い面を積む必要はない）。
    /// 頂点は置き場所からの相対座標。描画側が扇割りで三角形化するため凸の形で使うこと
    /// — 凹ませたい形は凸に割って並べる。
    pub def gradPolygon(vertices: List[DrawCmd.GradVertex], zIndex: Int32): Item =
        Item.Poly({ vertices = List.map(v -> v#pos, vertices),
                    color = vertices |> List.head |> Option.map(v -> v#color)
                                     |> Option.getWithDefault(white()),
                    alpha = 1.0, zIndex = zIndex, blend = DrawCmd.BlendMode.Normal,
                    grad = Some(List.map(v -> ({ color = v#color, alpha = v#alpha }: DrawCmd.VertexTint),
                                         vertices)),
                    triangles = None, texture = None })

    /// 絵を貼った三角形の列（Godot の Polygon2D の texture と uv）。頂点は置き場所からの相対座標、uv は絵の左上 (0, 0)・右下 (1, 1)。
    /// triangles は頂点の番号を 3 つずつ並べた列。頂点を毎コマ動かせば 1 枚の絵を曲げられる（髪・布・2D の骨アニメの mesh）。
    /// 色と濃さは tinted / fade で後がけする。
    pub def texturedPolygon(texture: String, vertices: List[{ pos = Vec2.Vec2, uv = Vec2.Vec2 }], triangles: Vector[Int32], zIndex: Int32): Item =
        Item.Poly({ vertices = List.map(v -> v#pos, vertices), color = white(), alpha = 1.0, zIndex = zIndex,
                    blend = DrawCmd.BlendMode.Normal, grad = None, triangles = Some(triangles),
                    texture = Some({ name = texture, uvs = List.map(v -> v#uv, vertices) }) })

    /// 上下 2 色の縦グラデ矩形（左上原点・サイズ指定）。空や夕暮れの背景の定番形。
    /// 濃さも変えたいとき（上へ消える光の帯など）は gradPolygon で頂点ごとに渡す。
    pub def vgrad(size: Vec2.Vec2, colors: { top = Color, bottom = Color }, zIndex: Int32): Item =
        gradPolygon(
            { pos = { x = 0.0, y = 0.0 },       color = colors#top,    alpha = 1.0 } ::
            { pos = { x = size#x, y = 0.0 },    color = colors#top,    alpha = 1.0 } ::
            { pos = { x = size#x, y = size#y }, color = colors#bottom, alpha = 1.0 } ::
            { pos = { x = 0.0, y = size#y },    color = colors#bottom, alpha = 1.0 } :: Nil,
            zIndex)

    // ── 図形の語彙（box / circle / polygon / ngon / star …）は RawDraw へ ──
    // 図形プリミティブは「材料」であり View で直接並べる物ではないため、置き場を分けてある。

    /// item を pos（左上）に置く純糖衣 — `{ at = pos, item = item }` と同じ値。
    /// item を最後に受けるので、修飾パイプの末尾にそのまま載る:
    /// `… |> Render.fade(0.6) |> Render.at(pos)`。
    /// 中心置きの図形はこれではなく RawDraw の At 族（boxAt / circleAt / ngonAt …）を使う —
    /// 中心→左上の換算と Poly のガード（atCenter）を迂回しないため。
    pub def at(pos: Vec2.Vec2, item: Item): PlacedItem =
        { at = pos, item = item }

    /// 飾り終えた「左上原点の item」（box / circle / text）を中心 center に置く
    /// （size はその item の見た目の大きさ。中心→左上の換算をここが済ませる）。
    /// Poly は受け付けず loud に落とす — 頂点が原点中心なので `{ at = center, item = … }` が
    /// そのまま中心置きであり、ここを通すと黙って半サイズずれる事故になるため。
    /// ガードは Clipped を剥がした葉で判定する（clip 矩形に包んでもすり抜けさせない）。
    pub def atCenter(center: Vec2.Vec2, size: Vec2.Vec2, item: Item): PlacedItem =
        match leafOf(item) {
            case Item.Poly(_) =>
                bug!("Render.atCenter: Poly は at がそのまま中心 — { at = center, item = … } と書く")
            case Item.MultiMesh2d(_) =>
                bug!("Render.atCenter: 群れの位置は at を原点にした値 — { at = center, item = … } と書く")
            case _ =>
                { at = { x = center#x - size#x / 2.0, y = center#y - size#y / 2.0 }, item = item }
        }

    /// Clipped を剥がした芯の item（ガード判定用 — clip 矩形は見ない）。
    def leafOf(item: Item): Item =
        match item {
            case Item.Clipped(c) => leafOf(c#inner)
            case leaf            => leaf
        }

    def solidStyle(): GameEngine.BoxStyle =
        DrawCmd.defaultStyle(white())

    // ── clip（スクリーン空間の切り抜き矩形）──

    /// item を rect（スクリーン空間・design px）で切り抜く。clip 矩形の外のピクセルは描かれない。
    /// 入れ子は交差。修飾（fade / scaled 等）は clip 矩形をスキップして中身に効く。
    /// 端のちらつきを避けるため rect は整数 design px で作ること。
    pub def clipped(rect: Rect2.Rect2, item: Item): Item =
        Item.Clipped({ rect = rect, inner = item })

    /// 置き場所つきの列をまとめて切り抜く近道（PiP・パネル内スクロールの出口で使う）。
    pub def clippedAll(rect: Rect2.Rect2, items: List[PlacedItem]): List[PlacedItem] =
        items |> List.map(p -> { item = clipped(rect, p#item) | p })

    // ── 修飾（稀な属性はパイプで重ねる。効かない種類の item は素通し）──

    /// 修飾を Clipped の clip 矩形越しに葉へ届ける。clip 矩形（rect）には触れない —
    /// 「clip は最後の見た目、修飾は中身」という一方向の重なりを保つ。
    def onLeaf(f: Item -> Item, item: Item): Item =
        match item {
            case Item.Clipped(c) => Item.Clipped({ inner = onLeaf(f, c#inner) | c })
            case leaf            => f(leaf)
        }

    /// 角を丸める（Box に効く）。
    pub def rounded(radius: Float64, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Box(b) =>
                Item.Box({ style = Some(DrawCmd.withCornerRadius(radius, styleOf(b#style))) | b })
            case Item.MultiMesh2d(_) => leaf
            case other => other
        }, item)

    /// 透明度（alpha）を指定した値にする（Sprite / Box / Poly / Text に効く。Text は字の画素の濃さ）。
    pub def fade(alpha: Float64, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Sprite(s) => Item.Sprite({ alpha = alpha | s })
            case Item.Box(b)    => Item.Box({ alpha = alpha | b })
            case Item.Poly(p)   => Item.Poly({ alpha = alpha | p })
            case Item.Text(t)   => Item.Text({ alpha = alpha | t })
            case Item.Shader(s) => Item.Shader({ alpha = alpha | s })
            case Item.MultiMesh2d(g) => Item.MultiMesh2d({ alpha = alpha | g })
            case other                => other
        }, item)

    /// 置き場所はそのままに、中身（Item）だけ入れ替える。`fade` や `rounded` のような
    /// 「Item を受けて Item を返す」修飾を、置き場所つきの物へ掛ける口。
    /// 修飾ごとに PlacedItem 版を増やさなくて済む。
    pub def overItem(f: Item -> Item \ ef, placed: PlacedItem): PlacedItem \ ef =
        { item = f(placed#item) | placed }

    /// 組み上がった列を丸ごと薄くする（`fade` の列版）。覆い・淡い層・消えていく残像に使う。
    pub def fadeAll(alpha: Float64, items: List[PlacedItem]): List[PlacedItem] =
        items |> List.map(placed -> overItem(fade(alpha), placed))

    /// ピクセルの重ね方を変える（Sprite / Box / Poly に効く。Text は文字の可読性が第一で対象外）。
    /// Add = 明るく足す（グロー・炎・魔法）、Multiply = 暗く沈める（影・暗くするオーバーレイ）。
    /// どちらも「自分より奥（小さい zIndex）に描かれた物」に効く — オーバーレイで暗くしたい物は
    /// オーバーレイより小さい z に置くこと。同じ zIndex 同士では draw の並べ順が奥/手前を決める
    /// （安定ソートは同順位を入力順のまま保つため、先に並べた物ほど奥＝ blend が効く側になる）。
    pub def blended(mode: DrawCmd.BlendMode, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Sprite(s) => Item.Sprite({ blend = mode | s })
            case Item.Box(b)    => Item.Box({ blend = mode | b })
            case Item.Poly(p)   => Item.Poly({ blend = mode | p })
            case Item.Shader(s) => Item.Shader({ blend = mode | s })
            case Item.MultiMesh2d(g) => Item.MultiMesh2d({ blend = mode | g })
            case other          => other
        }, item)

    /// 描画物 1 つの重なり順（Clipped は中身の z）。
    pub def zOf(item: Item): Int32 =
        match item {
            case Item.Sprite(s)  => s#zIndex
            case Item.Text(x)    => x#zIndex
            case Item.Box(b)     => b#zIndex
            case Item.Poly(p)    => p#zIndex
            case Item.Shader(s)  => s#zIndex
            case Item.Scene3d(s) => s#zIndex
            case Item.MultiMesh2d(g) => g#zIndex
            case Item.Clipped(c) => zOf(c#inner)
        }

    /// 組み上がった列を丸ごと d だけ動かす。
    /// 部品を 0 起点で組んでから最後に置き場所を与える書き方（盤の原点へ動かす・
    /// UI の枠の中へ入れる・粒を発生源へ運ぶ）がこれで 1 行になる。
    /// 中身（大きさ・頂点・z）には触らない — 動かすのは置き場所と、Clipped の clip 矩形。
    /// clip 矩形の規約: 平行移動と一様 scale は clip 矩形も追随・回転だけ据え置き（clip 矩形 = 画面平行の不変条件）。
    /// clip 矩形を置き去りにすると「中身だけ clip 矩形の外へ歩いて消える」— clip 矩形ごと動くのが組の意図。
    pub def movedAll(d: Vec2.Vec2, items: List[PlacedItem]): List[PlacedItem] =
        items |> List.map(placed ->
            { at = Vec2.add(d, placed#at),
              item = placed#item |> overClipRects(r ->
                  { position = Vec2.add(d, r#position), size = r#size }) })

    /// 組み上がった列を、pivot（画面座標）を不動点に factor 倍へ伸縮する（ズーム演出・
    /// 拡大プレビュー用）。at を pivot からの距離ごと伸縮し、中身は scaled に任せる —
    /// Box の style の太さ・Text の fontSize・Sprite の maskPolys の追随はそこが持つ。
    /// Clipped の clip 矩形も一緒に伸縮する（clip 矩形の規約: 平行移動と一様 scale は clip 矩形も追随・
    /// 回転だけ据え置き — movedAll と同じ）。
    /// 倍率は一様（Float64 1 つ）だけ受ける — 非等方だと回転済みの物や円が歪み、
    /// 「見た目を保ったまま大きさだけ変える」決まりが守れないため、型で締め出す。
    pub def scaledAllAround(factor: Float64, pivot: Vec2.Vec2, items: List[PlacedItem]): List[PlacedItem] =
        let stretch = v -> Vec2.add(pivot, Vec2.mul(Vec2.sub(v, pivot), factor));
        items |> List.map(placed ->
            { at = stretch(placed#at),
              item = placed#item
                  |> scaled(factor)
                  |> overClipRects(r ->
                      { position = stretch(r#position), size = Vec2.mul(r#size, factor) }) })

    /// Clipped の clip 矩形（入れ子は全段）だけを f で写す。葉（中身）には触らない —
    /// onLeaf の裏面で、「clip 矩形 = 画面平行」の規約を守る変換（平行移動・一様 scale）専用。
    def overClipRects(f: Rect2.Rect2 -> Rect2.Rect2, item: Item): Item =
        match item {
            case Item.Clipped(c) => Item.Clipped({ rect = f(c#rect), inner = overClipRects(f, c#inner) })
            case leaf            => leaf
        }

    /// 置き場所と頂点を step px の升目に載せる（ドット絵の升目に合わせて角を落とす）。
    /// なめらかな多角形をドット絵と同じ画面に置くと、そこだけ画素の階段が無くて浮くので揃える。
    /// step = 1.0 で 1 画素、2.0 なら 2 画素ぶんの粗さ。静的な絵（1 度だけ生成する層）向けで、
    /// 毎フレーム掛ける物ではない。
    ///
    /// 動かすのは位置だけで、大きさ（箱の size・絵の scale）は触らない — 大きさを丸めると
    /// 敷き詰めた面に隙間や重なりが出るため。半端な大きさの物を升目に載せたいなら、
    /// 呼ぶ側が整数の大きさで作ること。
    ///
    /// 群れ（multiMesh2d）は Poly の頂点と同じく、群れの中の位置（回転・大きさを掛けた後）が升目に載るよう位置の列を書き直す。
    pub def snapped(step: Float64, item: Item): Item =
        if (not Float64.isFinite(step) or step <= 0.0) item
        else onLeaf(leaf -> match leaf {
            case Item.Poly(p) => Item.Poly({ vertices = List.map(snapVec(step), p#vertices) | p })
            case Item.MultiMesh2d(g) => Item.MultiMesh2d(Render.Internal.MultiMeshItem.snapped(step, Vec2.zero(), Vec2.zero(), g))
            case other        => other
        }, item)

    /// snapped の列版（置き場所も升目に載せる）。
    /// 群れは 1 匹ずつの位置（置き場所 + 群れの中の位置）が升目に載るよう、置き場所を丸めて位置の列を書き直す
    /// （丸めがカメラの前に来る。回転・大きさが掛かった後に丸めると 1e-9 px 前後ずれうるので、置いた直後に掛ける）。
    pub def snappedAll(step: Float64, items: List[PlacedItem]): List[PlacedItem] =
        if (not Float64.isFinite(step) or step <= 0.0) items
        else items |> List.map(p -> snapPlaced(step, p))

    def snapPlaced(step: Float64, p: PlacedItem): PlacedItem =
        let (at, item) = snapItemAt(step, p#at, p#item);
        { at = at, item = item }

    /// 置き場所 at の item を升目へ載せた (置き場所, item)。Clipped は芯へ届けて clip 矩形は丸めない。
    def snapItemAt(step: Float64, at: Vec2.Vec2, item: Item): (Vec2.Vec2, Item) =
        match item {
            case Item.Clipped(c)     =>
                let (movedAt, inner) = snapItemAt(step, at, c#inner);
                (movedAt, Item.Clipped({ inner = inner | c }))
            case Item.MultiMesh2d(g) =>
                let newAt = snapVec(step, at);
                (newAt, Item.MultiMesh2d(Render.Internal.MultiMeshItem.snapped(step, at, newAt, g)))
            case other               => (snapVec(step, at), snapped(step, other))
        }

    def snapVec(step: Float64, v: Vec2.Vec2): Vec2.Vec2 =
        { x = Float64.round(v#x / step) * step, y = Float64.round(v#y / step) * step }

    /// 光る Pass に描く黒い影絵（光らない物が奥の灯りを隠すために使う）。描かない物は None。
    /// Normal の Sprite・Box・Poly と Text は色（Box の枠・縞・市松、Poly のグラデーションの頂点色を含む）を黒にして α は元のまま。
    /// Add と Multiply の物は None（全画面の暗くするオーバーレイやハロを影絵にすると灯りが全部消える）。
    /// Shader の面と Scene3d も None（半透明の水面や 3D の場面が丸ごと黒い箱になる）。Clipped は中身を影絵にして同じ rect で切る。
    pub def silhouette(item: Item): Option[Item] = Render.Internal.Silhouette.of(item)

    /// 列ごと影絵にする（影絵にならない物は列から外れる）。
    pub def silhouetteAll(items: List[PlacedItem]): List[PlacedItem] =
        items |> List.filterMap(placed -> silhouette(placed#item) |> Option.map(item -> { item = item | placed }))

    /// 絵の色を差し替える（Sprite と絵つきの多角形に効く。白 = 元の絵のまま）。同じ 1 枚の絵を、
    /// 色だけ変えて使い回すための関数 — 木や草を 1 本ずつわずかに違う色にすると、
    /// 並んでも単調にならない。
    ///
    /// 掛け算ではなく差し替えなので、すでに色が乗っている絵に重ねても足し合わさらない。
    /// 箱や絵の無い多角形は素通し（色を持つ場所が別なので、ここでは触らない）。
    pub def tinted(color: Color, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Sprite(sp) => Item.Sprite({ tint = color | sp })
            case Item.Poly(p) if not Option.isEmpty(p#texture) => Item.Poly({ color = color | p })
            case Item.MultiMesh2d(g) => Item.MultiMesh2d({ tint = Some(color) | g })
            case other           => other
        }, item)

    /// tinted の列版。
    pub def tintedAll(color: Color, items: List[PlacedItem]): List[PlacedItem] =
        items |> List.map(p -> { item = tinted(color, p#item) | p })

    /// 絵を多角形で型抜きする（Sprite にだけ効く。空 = 抜かない）。ガラス片・ちぎれた紙のような
    /// 「矩形でない切り出し」を、黒い覆いの偽装なしで一級にする口。
    /// polys の頂点は表示クアッドのローカル座標（design px・原点 = クアッドの左上・回転前）。
    /// rotation・反転はクアッドと同じ変換が掛かる — 破片の形は 1 回定義すれば、
    /// 回転は従来どおり turned / rotation に任せられる。
    /// 縁は AA なしの硬い縁（GL: ステンシル / SoftRaster: Java2D clip — docs/backend-parity.md）。
    /// GL では型抜き 1 体ごとに run の一括 draw から単発 draw に落ちる — 何百枚も撒く層には使わない。
    pub def masked(polys: List[List[Vec2.Vec2]], item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Sprite(s) => Item.Sprite({ maskPolys = polys | s })
            case Item.MultiMesh2d(_) => leaf
            case other          => other
        }, item)

    /// 絵を回した後で、中心を軸に画面の縦方向へ k 倍につぶす（Sprite にだけ効く。1.0 = つぶさない）。
    /// rotation と組むと四角が平行四辺形になる — sprite-stacking（輪切りを回して重ねる）で
    /// カメラを上下に傾ける口。型抜き（masked）の形も絵と一緒につぶれる。
    /// グループに掛けると、絵の 1 枚ずつがそれぞれ自分の中心でつぶれ、並べた位置（輪切りの縦のずらし）はつぶれない。
    /// 位置も縦に縮めたいなら、置き場所を呼び手で縮めてから掛ける（外に turned を重ねても平行四辺形は回らない）。
    /// WhyNot: scaled で縦を縮めて代わりにしない — scale は回す前に掛かるので、回した絵は長方形のまま。
    pub def squashedY(k: Float64, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Sprite(s) => Item.Sprite({ squashY = k | s })
            case Item.MultiMesh2d(_) => leaf
            case other          => other
        }, item)

    /// 飾りの無い箱（角丸・枠線・縞・市松・回転がどれも無い単色）を、同じ形の多角形へ直す。
    /// 静的レイヤー（1 度だけ GPU に生成する層）は多角形だけを生成の対象にするので、箱で組んだ絵を
    /// そこへ載せたいときの入口。飾りのある箱・箱以外はそのまま返す（生成されずに動的側へ残る）。
    pub def boxAsPoly(item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Box(b) =>
                if (Float64.abs(b#rotation) > 0.000001 or not plainStyle(b#style)) leaf
                else Item.Poly({ vertices = { x = 0.0, y = 0.0 } :: { x = b#size#x, y = 0.0 }
                                     :: { x = b#size#x, y = b#size#y } :: { x = 0.0, y = b#size#y } :: Nil,
                                 color = b#color, alpha = b#alpha, zIndex = b#zIndex,
                                 blend = b#blend, grad = None, triangles = None, texture = None })
            case Item.MultiMesh2d(_) => leaf
            case other => other
        }, item)

    /// boxAsPoly の列版。
    pub def boxesAsPolys(items: List[PlacedItem]): List[PlacedItem] =
        items |> List.map(p -> { item = boxAsPoly(p#item) | p })

    /// その箱が「ただの単色の矩形」か（角丸・枠線・縞・市松がどれも無い）。
    def plainStyle(style: Option[GameEngine.BoxStyle]): Bool =
        match style {
            case None    => true
            case Some(s) =>
                let DrawCmd.BoxStyle.BoxStyle(rad, bw, _br, _bg, _bb, ba,
                                              _sr, _sg, _sb, sa, _sw, _sp, _sd,
                                              _kr, _kg, _kb, ka, _kc) = s;
                Float64.abs(rad) < 0.000001
                    and Float64.abs(bw) < 0.000001
                    and ba == 0.0
                    and sa == 0.0
                    and ka == 0.0
        }

    /// 頂点列を左右に鏡映する（縦軸で x を反転・2 回で元に戻る）。polygon や Bezier の
    /// 輪郭・背骨に渡す前に使う。鏡映は頂点の上でだけ提供する（Text のような
    /// 鏡映できない物に flip を書くと型が合わない = 落ちる代わりにコンパイルで止まる）。
    pub def flipH(vertices: List[Vec2.Vec2]): List[Vec2.Vec2] =
        List.map(v -> { x = -1.0 * v#x, y = v#y }, vertices)

    /// 頂点列を上下に鏡映する（横軸で y を反転・2 回で元に戻る）。使い方は flipH と同じ。
    pub def flipV(vertices: List[Vec2.Vec2]): List[Vec2.Vec2] =
        List.map(v -> { x = v#x, y = -1.0 * v#y }, vertices)

    /// 頂点列を原点周りに t（1 周 = 1.0・正で時計回り = 画面の見た目どおり）回す。
    /// 回転の軸は「頂点をどこを原点に組むか」で決める（他エンジンの pivot と同じ考え方）:
    /// 原点中心の形なら中心回転、lineQuad の根元を原点に置けば時計の針になる。
    pub def rotated(t: Float64, vertices: List[Vec2.Vec2]): List[Vec2.Vec2] =
        let c = Num.cos(Num.tau() * t);
        let s = Num.sin(Num.tau() * t);
        List.map(v -> { x = v#x * c - v#y * s, y = v#x * s + v#y * c }, vertices)

    /// 任意の点 pivot 周りに回す（蝶番・ドア用の近道。pivot へ移して回して戻すのと同じ）。
    pub def rotatedAround(t: Float64, pivot: Vec2.Vec2, vertices: List[Vec2.Vec2]): List[Vec2.Vec2] =
        vertices
            |> List.map(v -> Vec2.sub(v, pivot))
            |> rotated(t)
            |> List.map(v -> Vec2.add(v, pivot))

    /// 1 点を pivot 周りに t 回す（rotatedAround の 1 点版）。
    def rotAbout(t: Float64, pivot: Vec2.Vec2, p: Vec2.Vec2): Vec2.Vec2 =
        rotatedAround(t, pivot, p :: Nil) |> List.head |> Option.getWithDefault(p)

    /// item を自分の軸で t（1 周 = 1.0）傾ける。軸は Box / Sprite が自分の中心、Text が置き場所、
    /// Poly が頂点の原点（＝置き場所）。Shader の面は傾かない — uv の向きが面と一緒に回ると
    /// 模様の意味が変わってしまうので、模様を回したいときは spec 側の Rotate を使う。
    pub def turned(t: Float64, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Sprite(s) => Item.Sprite({ rotation = s#rotation + t | s })
            case Item.Box(b)    => Item.Box({ rotation = b#rotation + t | b })
            case Item.Text(x)   => Item.Text({ rotation = x#rotation + t | x })
            case Item.Poly(p)   => Item.Poly({ vertices = rotated(t, p#vertices) | p })
            case Item.MultiMesh2d(g) => Item.MultiMesh2d({ rotation = g#rotation + t | g })
            case other          => other
        }, item)

    /// 置き場所つきの列を、pivot（画面座標）のまわりに丸ごと t 傾ける。カード 1 枚のように
    /// 複数部品で 1 つの物を作っているとき、これを通せば全体が 1 枚の板のように傾く
    /// （各部品を自分の軸で回しつつ、置き場所も pivot のまわりを回る）。
    /// 注意: clip 矩形（clipped）の枠は傾かない — 中身だけが回る。centered=false のスプライトは
    /// 中心位置がここでは分からないため左上を軸に回る（既定の centered=true ならズレない）。
    pub def turnedAll(t: Float64, pivot: Vec2.Vec2, items: List[PlacedItem]): List[PlacedItem] =
        items |> List.map(placed -> {
            let anchor = anchorOf(placed);
            let shift = Vec2.sub(rotAbout(t, pivot, anchor), anchor);
            { at = Vec2.add(placed#at, shift), item = turned(t, placed#item) }
        })

    /// 置き場所つきの列を、pivot（画面座標）のまわりに t（1 周 = 1.0）回す純関数。
    /// at を pivot まわりに公転させ、中身は自分の軸で t 自転する: Sprite / Box / Text は
    /// rotation に t を加算、Poly は頂点を自前回転（絶対座標で組んだ lineSeg / polygon が
    /// そのまま正しく回る）、Clipped は中身だけ回して clip 矩形は据え置き（clip 矩形が画面に平行という決まりを保つ）。
    /// Shader の面は非対応 — そのまま返す（uv の向きが面と回ると模様の意味が変わるため。
    /// 模様を回したいときは spec 側の Rotate を使う）。3D の場面もそのまま返す（向きはカメラの yaw で変える）。
    /// turnedAll と違い anchor（Box の中心）を見ない素朴な at 公転 — Box を「1 枚の板」として
    /// 回したいときは turnedAll、破片に細物（ハイライトの Poly など）を追随させるのはこちら。
    pub def rotatedAroundAll(t: Float64, pivot: Vec2.Vec2, items: List[PlacedItem]): List[PlacedItem] =
        items |> List.map(placed -> match leafOf(placed#item) {
            case Item.Shader(_)  => placed
            case Item.Scene3d(_) => placed
            case Item.MultiMesh2d(_) => { at = rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
            case _               => { at = rotAbout(t, pivot, placed#at), item = turned(t, placed#item) }
        })

    /// その item が「自分の軸で回るときの中心」（画面座標）。turnedAll はこの点を pivot の
    /// まわりに動かすことで、部品の自転と公転を噛み合わせる。
    def anchorOf(placed: PlacedItem): Vec2.Vec2 =
        match leafOf(placed#item) {
            case Item.Box(b) => Vec2.add(placed#at, Vec2.div(b#size, 2.0))
            case Item.MultiMesh2d(_) => placed#at
            case _           => placed#at
        }

    /// 枠線を付ける（Box に効く）。
    pub def outline(color: Color, width: Float64, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Box(b) =>
                Item.Box({ style = Some(DrawCmd.withBorder(color, width, 1.0, styleOf(b#style))) | b })
            case Item.MultiMesh2d(_) => leaf
            case other => other
        }, item)

    /// 濃さつきの枠線を付ける（Box に効く）。outline は枠が常に不透明 — 中身を邪魔しない
    /// 薄い枠（ホバー枠・ガイド線）はこちらで alpha を渡す。同型の引数の取り違えを防ぐため
    /// 名前つきで渡す。
    pub def outlineA(border: { color = Color, alpha = Float64, width = Float64 }, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Box(b) =>
                Item.Box({ style = Some(DrawCmd.withBorder(border#color, border#width, border#alpha,
                                                           styleOf(b#style))) | b })
            case Item.MultiMesh2d(_) => leaf
            case other => other
        }, item)

    /// 縞模様を敷く（Box に効く）。dir は 0 = 斜め 45° / 1 = 横縞 / 2 = 縦縞。
    pub def striped(stripe: { color = Color, alpha = Float64, width = Float64, period = Float64, dir = Int32 },
                    item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Box(b) =>
                Item.Box({ style = Some(DrawCmd.withStripe(stripe#color, stripe#alpha, stripe#width,
                                                           stripe#period, stripe#dir,
                                                           styleOf(b#style))) | b })
            case Item.MultiMesh2d(_) => leaf
            case other => other
        }, item)

    /// 市松のタイルを重ねる（Box に効く）。PC-98 の網ディザ風。
    pub def checker(c: { color = Color, alpha = Float64, cell = Float64 }, item: Item): Item =
        onLeaf(leaf -> match leaf {
            case Item.Box(b) =>
                Item.Box({ style = Some(DrawCmd.withChecker(c#color, c#alpha, c#cell,
                                                            styleOf(b#style))) | b })
            case Item.MultiMesh2d(_) => leaf
            case other => other
        }, item)

    /// 大きさ系の属性を factor 倍する（全種類の item に効く）。camera の zoom 適用の芯:
    /// Box は size と style の太さ、Sprite は scale、Text は fontSize、Poly は頂点を、
    /// それぞれ一様に伸縮する。置き場所（at）は持たないので呼び側が伸縮する。
    /// 注意: これ単体では置き場所はそのままで中身だけ伸びる = Box は左上を軸に右下へ育ち、
    /// circleAt / boxAt が済ませた中心→左上の換算も崩れる。単に物を大きく見せたいときは
    /// これではなく boxAt のサイズや sprite の scale を変えること。正しく見えるのは、at にも
    /// 同じ倍率を掛ける camera 経路（CameraRig.centerOn）だけ。
    pub def scaled(factor: Float64, item: Item): Item =
        // 等倍は恒等 — zoom 1.0 の camera 経路で全 item を作り直さない。
        if (factor == 1.0) item else
        onLeaf(leaf -> match leaf {
            case Item.Sprite(s) =>
                // maskPolys はクアッドのローカル px なので、クアッドと一緒に伸縮しないと
                // 型抜きの形だけ置き去りになる（Shader の mask と同じ扱い）。
                Item.Sprite({ scale = { x = s#scale#x * factor, y = s#scale#y * factor },
                              maskPolys = s#maskPolys |> List.map(poly ->
                                  poly |> List.map(v -> Vec2.mul(v, factor))) | s })
            case Item.Text(t)   => Item.Text({ fontSize = t#fontSize * factor,
                                               wrapWidth = Option.map(w -> w * factor, t#wrapWidth) | t })
            case Item.Box(b)    =>
                let style1 = b#style |> Option.map(s -> DrawCmd.scalePx(factor, s));
                Item.Box({ size = { x = b#size#x * factor, y = b#size#y * factor }, style = style1 | b })
            case Item.Poly(p)   => Item.Poly({ vertices = List.map(v -> Vec2.mul(v, factor), p#vertices) | p })
            case Item.Shader(s) =>
                Item.Shader({ rect = { position = Vec2.mul(s#rect#position, factor),
                                       size = Vec2.mul(s#rect#size, factor) },
                              mask = s#mask |> List.map(poly ->
                                  poly |> List.map(v -> Vec2.mul(v, factor))) | s })
            // カメラの画角はそのまま — 場面の矩形が伸びれば中の絵も同じ割合で伸びる。
            case Item.Scene3d(s) => Item.Scene3d({ size = Vec2.mul(s#size, factor) | s })
            // 群れごと at を軸に広がる（間隔も）。1 匹ずつ大きくするのは MultiMesh2d.withScales。
            case Item.MultiMesh2d(g) => Item.MultiMesh2d({ scale = g#scale * factor | g })
            case Item.Clipped(_) => bug!("Render.scaled: onLeaf が Clipped を剥がすのでここには届かない")
        }, item)

    /// 修飾の土台になる style（無ければ solid）。
    def styleOf(style: Option[GameEngine.BoxStyle]): GameEngine.BoxStyle =
        Option.getWithDefault(solidStyle(), style)

    // ── レンダーターゲット（描いた結果を読み返せる描き込み先。Pass に描いて blit で貼る）──

    /// 本編より先にレンダーターゲットへ描く 1 枚ぶんの宣言（App.withPassPlan の計画に並べる）。
    /// name はそのままテクスチャ名になり、本編から Render.sprite(name, z) で貼れる。
    /// ターゲットの寸法は常に design 解像度（投影が design 前提で固定されているため —
    /// 別寸法のターゲットは投影の差し替えごと将来の拡張）。clear は開くたびの前の中身の始末
    /// （RenderTarget.LoadOp: Keep = 残す（残像）・Clear = その色の不透明・
    /// ClearTransparent = 透明。明部だけ描くターゲットは ClearTransparent にすると
    /// Normal 合成でも下の絵が生きる）。
    /// items の中の Shader 面も本編と同じく (zIndex, 追加順) で描かれる。面の tex / blur と sprite が読める名前は
    /// 「前に宣言した Pass（このコマの中身）」「自分の名前（前のコマの history）」「普通のテクスチャ」。
    /// まだ描いていない Pass を読むと黒（resolvePassReads）。
    /// sprite で貼る時の標本は最近傍（NEAREST）を保証する — 縮小→再拡大のピクセライズ/モザイクは
    /// これに依存してよい。補間は読む側（ShaderDoc の sampler）で opt-in にする。
    pub type alias Pass = {
        name = String,
        clear = RenderTarget.LoadOp,
        items = List[PlacedItem]
    }

    /// レンダーターゲット（Pass の name）を design 全面へ等倍で貼る（中心置き）。ターゲットは
    /// 常に design 解像度なので等倍 = 全面ぴったり。blend / alpha / tint は
    /// overItem + blended / fade / tinted で後がけする。
    pub def blit(name: String, design: Vec2.Vec2, z: Int32): PlacedItem =
        { at = { x = design#x / 2.0, y = design#y / 2.0 }, item = sprite(name, z) }

    /// レンダーターゲット name の一部 src（ターゲット上の px 矩形）を、at を中心に size の
    /// 四角へ伸縮して貼る。表示の大きさは「切り出した src の大きさ × scale」なので
    /// scale = size / src の大きさ（ターゲットの解像度に依らない）。
    /// 反転圧縮・パネルへの縮小・モザイク拡大が全部この 1 本で書ける。
    /// blend / alpha / tint / 反転は overItem + blended / fade / tinted 等で後がけする。
    pub def blitRegion(spec: { name = String, src = Rect2.Rect2,
                               at = Vec2.Vec2, size = Vec2.Vec2, z = Int32 }): PlacedItem =
        { at = spec#at,
          item = Item.Sprite({ texture = spec#name, tint = white(), alpha = 1.0,
              scale = { x = spec#size#x / spec#src#size#x, y = spec#size#y / spec#src#size#y },
              rotation = 0.0, centered = true, flipH = false, flipV = false,
              sourceRect = Some(spec#src), zIndex = spec#z,
              blend = DrawCmd.BlendMode.Normal, maskPolys = Nil, squashY = 1.0 }) }

    /// Pass 1 枚を描き出し側の宣言（engine_tools の HeadlessRender.PassSpec と同形のレコード）へ
    /// 詰め替える。Shader 面は surfaces に分け（ShaderEval が画素ごとに描く）、3D の場面は scenes に分け、残りを drawables にする。
    /// 倍率は 1.0・読みの書き換えはしない 1 枚用 — **Pass の列は passSpecsOf を通す**（まだ描いていない Pass の読みと
    /// history の書き換えを実機と同じにするため）。
    /// textureInfoOf は region 付き sprite の UV 解決口（region を使わない pass なら
    /// `_ -> None` でよい）。
    pub def passSpecOf(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef, p: Pass): PassSpecRec \ ef =
        passSpecScaled(textureInfoOf, RenderTarget.defaultDescriptor(), p)

    /// 描き出し側の Pass 1 枚の宣言（HeadlessRender.PassSpec と同じ欄）。
    pub type alias PassSpecRec = {
        name = String, clear = RenderTarget.LoadOp,
        drawables = List[GameEngine.Drawable],
        polygons = List[GameEngine.PolygonRenderCmd],
        surfaces = List[ShaderSurface],
        scenes = List[Scene3d.RenderCmd],
        target = RenderTarget.Descriptor
    }

    /// target の scale は RenderTarget.scaleOf で範囲に収めて入れる（描き出し側は読むだけ）。
    def passSpecScaled(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef, target: RenderTarget.Descriptor, p: Pass): PassSpecRec \ ef =
        let (ds, ps) = drawWith(textureInfoOf, withoutScenes3d(withoutShaders(p#items)));
        { name = p#name, clear = p#clear, drawables = ds, polygons = ps,
          surfaces = shaderSurfaces(p#items), scenes = drawScenes3d(p#items),
          target = { scale = RenderTarget.scaleOf(target) | target } }

    /// Pass の計画を描き出し側の宣言の列へ。実機（App.withPassPlan）と同じ resolvePassReads を通し、
    /// 倍率は plan#targets から読む。issues は呼び手が知らせる。
    pub def passSpecsOf(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef, plan: PassPlan):
            { specs = List[PassSpecRec], issues = List[PassPlanIssue] } \ ef =
        let resolved = resolvePassReads(Set.empty(), plan);
        let specs = resolved#plan#passes |> List.map(p ->
            passSpecScaled(textureInfoOf, targetDescriptorOf(resolved#plan, p#name), p));
        { specs = specs, issues = resolved#issues }

    // ── Pass の計画（列と、名前ごとのターゲットの作り方）──

    /// 本編より先に描く Pass の列と、名前ごとのターゲットの作り方をまとめた 1 つの宣言。
    /// 実機（App.withPassPlan）と描き出し（passSpecsOf）が同じこれを読むので、倍率を片方だけ書き忘れられない。
    /// 組む時は `{ targets = m | Render.passPlan(passes) }` の形で書く（欄を足してもゲームの字が止まらないように）。
    /// passes = 宣言順に描く Pass、targets = Pass の名前 → 作り方（書かなかった名前は RenderTarget.defaultDescriptor()）。
    pub type alias PassPlan = { passes = List[Pass], targets = Map[String, RenderTarget.Descriptor] }

    /// 作り方を全部既定にした計画。
    pub def passPlan(passes: List[Pass]): PassPlan = { passes = passes, targets = Map.empty() }

    /// 2 つの計画を a の後ろに b をつないで 1 つにする（a の Pass が先に描かれ、b の Pass は a の Pass を名前で読める）。
    /// 名前が両方にあれば足さず、重なった名前ごとに DuplicatePass を返す（PostStack の計画をゲームの計画に足す口）。
    pub def mergePassPlans(a: PassPlan, b: PassPlan): Result[List[PassPlanIssue], PassPlan] =
        let names = a#passes |> List.map(p -> p#name) |> List.toSet;
        let clashes = b#passes |> List.filter(p -> Set.memberOf(p#name, names)) |> List.map(p -> PassPlanIssue.DuplicatePass(p#name));
        if (not List.isEmpty(clashes)) Err(clashes)
        else Ok({ passes = List.append(a#passes, b#passes), targets = Map.union(a#targets, b#targets) })

    /// 計画の中の、読み方・宣言の問題（resolvePassReads が知らせる物）。payload は (Pass の名前, 読んだ名前)。
    pub enum PassPlanIssue with Eq, ToString {
        /// 宣言順で後ろの Pass を読む（forward reference）。黒を読む。
        case ReadsLaterPass(String, String)
        /// このコマで宣言していない古いターゲットを読む。黒を読む。
        case ReadsUndeclaredTarget(String, String)
        /// 同じ名前の Pass の 2 回目以降（描かない）。
        case DuplicatePass(String)
        /// 名前に '@' を含む Pass（history の別名と混ざるので描かない）。
        case ReservedPassName(String)
        /// targets に書いたが Pass に無い名前（倍率が効いていない）。
        case UnknownDescriptor(String)
        /// targets の scale が範囲（0 より大きく 1 以下）の外。1 に直して描く。payload は (Pass の名前, 書いた scale)。
        case ScaleOutOfRange(String, Float64)
    }

    /// Pass の名前 → このコマで使うターゲットの倍率（RenderTarget.scaleOf で範囲に収めた値）。
    pub def targetScaleOf(plan: PassPlan, name: String): Float64 =
        RenderTarget.scaleOf(targetDescriptorOf(plan, name))

    /// Pass の名前 → ターゲットの作り方（書かなかった名前は RenderTarget.defaultDescriptor()）。寸法は RenderTarget.texelSizeOf で決める。
    pub def targetDescriptorOf(plan: PassPlan, name: String): RenderTarget.Descriptor =
        Map.getWithDefault(name, RenderTarget.defaultDescriptor(), plan#targets)

    /// Pass の items の読みを書き換えた計画と、問題の一覧。
    /// 前に宣言した Pass と普通のテクスチャはそのまま・自分の名前は RenderTarget.historyName・後ろの Pass と、knownTargets にあって
    /// このコマで宣言していない名前は missingName へ。同名の 2 回目以降と '@' を含む名前の Pass は列から外す。
    /// knownTargets = これまでに Pass として宣言した名前（実機はコマをまたいで増えるだけ・描き出しは空）。
    pub def resolvePassReads(knownTargets: Set[String], plan: PassPlan): { plan = PassPlan, issues = List[PassPlanIssue] } =
        Render.Internal.PassReads.resolve(knownTargets, plan)

    // ── extract / 射影（lib が Drawable を1回だけ組む）──

    /// draw list 全体を描画命令へ（zIndex 順は render_gl が stable sort する）。
    /// Sprite / Text / Box は Drawable、Poly は置き場所を頂点に織り込んだ PolygonRenderCmd になる —
    /// 呼び側は 1 本のリストを組むだけで、2 系統への振り分けはここで終わる。
    pub def draw(items: List[PlacedItem]): (List[GameEngine.Drawable], List[GameEngine.PolygonRenderCmd]) =
        Render.Internal.Extract.drawInto((item, pos) -> toDrawables(item, pos), items)

    /// `draw` の atlas 注入版。Sprite の region UV を textureInfoOf で解決しつつ、
    /// Poly も PolygonRenderCmd へ振り分ける（draw と同じ 2 列を返す）。
    /// region 付き sprite と Poly が同じ列に混ざる UI（UiRender）の描画口。
    pub def drawWith(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef,
                     items: List[PlacedItem]): (List[GameEngine.Drawable], List[GameEngine.PolygonRenderCmd]) \ ef =
        Render.Internal.Extract.drawIntoAtlas(textureInfoOf, items)

    /// そのフレームに描く字の集合の指紋（テクスチャ名と文の codepoint を織り込んだ Int64）。
    /// 「前フレームと同じ字を描くか」を安く見分ける鍵。文字列の集合そのものを組んで
    /// 毎フレーム比較する形にしないのは、比較のほうが missingGlyphs 本体と同じだけ
    /// 掛かって本末転倒になるため。
    /// 文は Java の 32bit hash 経由でなく codepoint を直接多項式へ fold する — 32bit hash を
    /// 素材にすると、文どうしがその 32bit で衝突した時点で 64bit 指紋も丸ごと潰れるため。
    pub def glyphFingerprint(items: List[PlacedItem]): Int64 =
        items |> List.foldLeft((acc, placed) -> {
            let leaf = match placed#item {
                case Item.Clipped(_) => fst(unwrapClip(placed#item, None))
                case other           => other
            };
            match leaf {
                case Item.Text(t) =>
                    let withTexture = acc * 1099511628211i64 + Int32.toInt64(Hash.hash(t#fontAtlas#textureName));
                    t#text |> String.toList |> List.foldLeft((inner, ch) -> {
                        let cp = TextLayout.charToCodePoint(ch);
                        inner * 1099511628211i64 + Int32.toInt64(cp)
                    }, withTexture)
                case Item.MultiMesh2d(_) => acc
                case _ => acc
            }
        }, -3750763034362895579i64)

    /// 描く物が名前で引く絵とフォント（sprite と絵つきの多角形の texture・Shader 面の tex 場・字のフォントのアトラスの texture 名）。
    /// Clipped は中身を見る。3D の場面の中は数えない（BackgroundLoad が受け持つ）。
    pub def assetNames(items: List[PlacedItem]): Set[String] = unsafe IO {
        let texNamesOf = specTable();
        items |> List.foldLeft((acc, placed) -> match unwrapClip(placed#item, None) {
            case (Item.Sprite(s), _) => Set.insert(s#texture, acc)
            case (Item.Poly(p), _)   => p#texture |> Option.map(t -> Set.insert(t#name, acc)) |> Option.getWithDefault(acc)
            case (Item.Text(t), _)   => Set.insert(t#fontAtlas#textureName, acc)
            case (Item.Shader(s), _) => List.foldLeft((names, n) -> Set.insert(n, names), acc, cachedBySpec(texNamesOf, ShaderDoc.texNames, s#spec))
            case (Item.MultiMesh2d(g), _) => Set.insert(Render.Internal.MultiMeshItem.textureOf(g), acc)
            case _                   => acc
        }, Set.empty())
    }

    /// 描く物のうち、フォントのアトラスにまだ無い字を「テクスチャ名 → 字」で集める。
    /// 起動時に用意するのは「ソースとアセットに書いてある字」なので、実行中に計算で作った字や
    /// プレイヤーが入れた名前はここに出てくる。渡した先（描画部）が作って足す。
    /// たいていは空なので、毎フレーム呼んでよい。
    pub def missingGlyphs(items: List[PlacedItem]): Map[String, Set[Int32]] =
        items |> List.foldLeft((acc, placed) -> {
            let (leaf, _clip) = unwrapClip(placed#item, None);
            match leaf {
                case Item.Text(t) if not hasMissingGlyph(t#fontAtlas, t#text, 0, String.length(t#text)) => acc
                case Item.Text(t) =>
                    let atlas = t#fontAtlas;
                    let missing = t#text |> String.toList |> List.filterMap(ch -> {
                        let cp = TextLayout.charToCodePoint(ch);
                        // 改行は字ではない（レイアウトの区切り）。
                        if (cp == 10 or Map.memberOf(cp, atlas#glyphs)) None else Some(cp)
                    });
                    if (List.isEmpty(missing)) acc
                    else {
                        let had = Map.get(atlas#textureName, acc) |> Option.getWithDefault(Set.empty());
                        Map.insert(atlas#textureName, Set.union(had, List.toSet(missing)), acc)
                    }
                case Item.MultiMesh2d(_) => acc
                case _ => acc
            }
        }, Map.empty())

    // 先に字の列を作らずに見る — 欠けた字はたいてい無く、毎コマすべての字の列を作って捨てることになるため。
    def hasMissingGlyph(atlas: FontAtlas, text: String, i: Int32, n: Int32): Bool =
        if (i >= n) false
        else {
            let cp = TextLayout.charToCodePoint(String.charAt(i, text));
            if (cp != 10 and not Map.memberOf(cp, atlas#glyphs)) true
            else hasMissingGlyph(atlas, text, i + 1, n)
        }

    /// Shader 面だけを取り出して Platform.Draw2d.drawSurface が受ける描画依頼へ変換する（GL 経路専用）。
    /// programOf は Spec → コンパイル済みプログラムのハンドル（バックエンドが用意）。
    /// Clipped に包まれた Shader も剥がして拾う。GL の無い経路はこれを呼ばず、SoftRaster は shaderSurfaces、
    /// 命令だけの経路は draw / drawWith に任せる（drawWith はテクスチャ 1 枚を読むだけの面をスプライトにし、
    /// ほかは代表色ベタ塗り。docs/shader-doc.md の「F8 の止めた画面」）。F8 で止めた画面も GL なのでこれを使う。
    pub def drawShaders(programOf: ShaderDoc.Spec -> GpuHandle.ShaderProgram \ ef,
                        items: List[PlacedItem]): List[DrawCmd.SurfaceRenderCmd] \ ef =
        // WhyNot: SpecFacts.fresh() を渡して drawShadersWith を呼ばない — 純粋な表は closure の中へ畳まれて面ごとに空になりうる。表を作って引く所を factsOnce の 1 つの unsafe IO の塊に閉じる。
        Render.Internal.SpecFacts.drawShadersBy(Render.Internal.SpecFacts.factsOnce, programOf, items)

    /// GL の無い経路（描き出し / SoftRaster）が ShaderEval で面を描くための純データ。
    /// drawShaders（GL 用・program ハンドル入り）の headless 版 — バックエンドに依らない値だけ持つ。
    pub type alias ShaderSurface = {
        rect = Rect2.Rect2, spec = ShaderDoc.Spec, time = Float64,
        mask = List[List[Vec2.Vec2]], zIndex = Int32, blend = DrawCmd.BlendMode }

    /// Shader 面を純データ（ShaderSurface）で取り出す（描き出し / SoftRaster 用）。
    /// 座標の扱いは drawShaders と同一: 位置は placed#at、mask は rect 左上相対 + at。
    /// これを SoftRaster の surfaces に渡すと、draw の代表色ベタ塗りの代わりに
    /// ShaderEval の画素評価で描ける（draw 側からは withoutShaders で外して二重にしない）。
    pub def shaderSurfaces(items: List[PlacedItem]): List[ShaderSurface] =
        items |> List.filterMap(placed -> {
            let (leaf, _clip) = unwrapClip(placed#item, None);
            match leaf {
                case Item.Shader(s) =>
                    Some({ rect = { position = placed#at, size = s#rect#size },
                           spec = ShaderDoc.Internal.bindRectSize(s#rect#size, ShaderDoc.bindParams(s#params, foldAlpha(s#alpha, s#spec))), time = s#t,
                           mask = s#mask |> List.map(poly ->
                               poly |> List.map(v -> Vec2.add(placed#at, v))),
                           zIndex = s#zIndex, blend = s#blend })
                case Item.MultiMesh2d(_) => None
                case _ => None
            }
        })

    /// GL の無い道へ渡す Spec: 面の濃さを場の alpha への掛け算に畳む（1.0 ならそのまま）。
    /// CPU はシェーダーを作らないので、Spec が毎コマ違っても重くならない。GL は uAlpha で同じ式（clamp(場の alpha × 濃さ)）になる。
    def foldAlpha(k: Float64, spec: ShaderDoc.Spec): ShaderDoc.Spec =
        if (k == 1.0) spec
        else match spec#out {
            case ShaderDoc.Out.Fill(fill) =>
                { out = ShaderDoc.Out.Fill({ alpha = ShaderDoc.Field.Bin({ op = ShaderDoc.BinOp.Mul,
                        a = fill#alpha, b = ShaderDoc.Field.Const(k) }) | fill }) | spec }
        }

    /// 面（Item.Shader）か 3D の場面（Item.Scene3d）の後ろに同じ zIndex の他の描き物を並べた z と、
    /// 面と場面が同じ z に並んだ z（小さい順）。描き手は同じ z の中を種類の順
    /// （tiles → sprites → polygons → static → surfaces → scenes。docs/z-bands.md）で描くので、面と場面は並びに関わらず
    /// 一番手前になり、後ろに並べたドット絵や字を覆う。並びどおりに重ねたいなら、z を分ける（手前の物を大きい z へ）。
    /// App は面か場面のある画面でこれを見て、z ごとに 1 度だけ知らせる。描き出しのテストからも呼べる（純粋）。
    // WhyNot: 面どうし・場面どうしの同じ z は数えない — 同じ種類の中は並びの順で描かれ、並びが効く。
    pub def surfaceZShared(items: List[PlacedItem]): List[Int32] =
        let (_, _, shared) = items |> List.foldLeft((acc, placed) -> {
            let (surfaceZs, sceneZs, found) = acc;
            let (leaf, _clip) = unwrapClip(placed#item, None);
            let z = zOf(leaf);
            match leaf {
                case Item.Shader(_)  =>
                    (Set.insert(z, surfaceZs), sceneZs, if (Set.memberOf(z, sceneZs)) Set.insert(z, found) else found)
                case Item.Scene3d(_) =>
                    (surfaceZs, Set.insert(z, sceneZs), if (Set.memberOf(z, surfaceZs)) Set.insert(z, found) else found)
                case Item.MultiMesh2d(_) =>
                    if (Set.memberOf(z, surfaceZs) or Set.memberOf(z, sceneZs)) (surfaceZs, sceneZs, Set.insert(z, found)) else acc
                case _               =>
                    if (Set.memberOf(z, surfaceZs) or Set.memberOf(z, sceneZs)) (surfaceZs, sceneZs, Set.insert(z, found)) else acc
            }
        }, ((Set.empty(): Set[Int32]), (Set.empty(): Set[Int32]), (Set.empty(): Set[Int32])));
        Set.toList(shared)

    /// Shader 面を除いた PlacedItem 列（GL 経路で draw に渡す前に外す — 本物のシェーダーは
    /// drawShaders + Platform.Draw2d.drawSurface が別チャンネルで描くので、draw の代表色ベタ塗りと二重にしない）。
    pub def withoutShaders(items: List[PlacedItem]): List[PlacedItem] =
        items |> List.filter(placed -> {
            let (leaf, _clip) = unwrapClip(placed#item, None);
            match leaf {
                case Item.Shader(_) => false
                case Item.MultiMesh2d(_) => true
                case _              => true
            }
        })

    /// 3D の場面だけを取り出して Platform.Draw3d.drawScene3d が受ける命令へ（GL 経路専用。Clipped も剥がして拾う）。
    /// 位置は placed#at（カメラの平行移動とズームを済ませた点）、大きさは scaled 済みの cmd#size。
    /// Clipped の矩形（入れ子は交差）は命令の clip に写す — GL はその矩形と場面の矩形の重なりの外を描かない。
    pub def drawScenes3d(items: List[PlacedItem]): List[Scene3d.RenderCmd] =
        items |> List.filterMap(placed -> match placed#item {
            case Item.Scene3d(sc) => Some({ at = placed#at, clip = None, scene = sc })
            case Item.MultiMesh2d(_) => None
            case Item.Clipped(_)  =>
                let (leaf, clip) = unwrapClip(placed#item, None);
                match leaf {
                    case Item.Scene3d(sc) => Some({ at = placed#at, clip = clip, scene = sc })
                    case Item.MultiMesh2d(_) => None
                    case _                => None
                }
            case _                => None
        })

    /// 3D の場面を除いた PlacedItem 列（GL 経路と CPU の描き出しで drawWith に渡す前に外す — 場面は drawScenes3d が
    /// 別に運ぶので、toDrawables の代わりの暗い矩形を同じ z に重ねない）。
    pub def withoutScenes3d(items: List[PlacedItem]): List[PlacedItem] =
        items |> List.filter(placed -> {
            let (leaf, _clip) = unwrapClip(placed#item, None);
            match leaf {
                case Item.Scene3d(_) => false
                case Item.MultiMesh2d(_) => true
                case _               => true
            }
        })

    /// CPU の描き出しへ渡す物（engine_tools の HeadlessRender.SoftScene と同じ欄）。
    // WhyNot: HeadlessRender.SoftScene を直に返さない — engine_world は engine_tools を参照しない層。欄が同じなので
    //   そのまま renderPngSoft に渡せる。
    pub type alias SoftSceneRec = {
        drawables = List[GameEngine.Drawable],
        polygons = List[GameEngine.PolygonRenderCmd],
        surfaces = List[ShaderSurface],
        scenes = List[Scene3d.RenderCmd],
        multiMeshCounts = List[Int32]
    }

    /// 描き物の列を CPU の描き出しへ渡す形にまとめる（HeadlessRender.renderPngSoft にそのまま渡せる）。
    /// Shader 面は surfaces、3D の場面は scenes に分け、drawables と polygons からは外す（二重に描かない）。
    /// textureInfoOf は region 付き sprite の UV 解決口（drawWith と同じ。region を使わないなら `_ -> None`）。
    pub def softSceneOf(textureInfoOf: String -> Option[GameEngine.TextureInfo] \ ef,
                        items: List[PlacedItem]): SoftSceneRec \ ef =
        let (ds, ps) = drawWith(textureInfoOf, withoutScenes3d(withoutShaders(items)));
        { drawables = ds, polygons = ps, surfaces = shaderSurfaces(items), scenes = drawScenes3d(items),
          multiMeshCounts = multiMeshCountsOf(items) }

    /// 群れごとの匹の数（Clipped の中も数える）。描き出しの予算が群れ 1 つを 1 個と数えるために、renderPngFull へ渡る。
    def multiMeshCountsOf(items: List[PlacedItem]): List[Int32] =
        items |> List.filterMap(placed -> match leafOf(placed#item) {
            case Item.MultiMesh2d(g) => Some(Render.Internal.MultiMeshItem.countOf(g))
            case _                   => None
        })

    /// Clipped を剥がし、(芯の item, 有効な clip 矩形) を返す。入れ子の clip 矩形は交差する。
    // WhyNot: 毎コマ全件を回す呼び手（glyphFingerprint・drawShaders・drawScenes3d・Extract.pushPlaced）は Clipped の時だけ呼ぶ — 返すたびに
    //   箱（Value$・48 B）が出来、2000 個 × 3 本で 1 コマ約 290 KB。leafOf などの小さな def に包んでも呼び出しが残る限り箱も残る。
    def unwrapClip(item: Item, clip: Option[Rect2.Rect2]): (Item, Option[Rect2.Rect2]) =
        match item {
            case Item.Clipped(c) =>
                let merged = match clip {
                    case None    => Some(c#rect)
                    case Some(r) => Some(Rect2.intersect(r, c#rect))
                };
                unwrapClip(c#inner, merged)
            case leaf => (leaf, clip)
        }

    /// World 由来 Drawable 群に camera のズーム倍率を適用する（位置は `Projection.applyToWorldPos` で
    /// screenPos を出した後の共通後処理）。render-from-World の各オーバーレイ（ユニット / 背景 / 範囲表示 /
    /// フォグ等）が共有する camera 適用 spine。Drawable の scale は sprite の拡大率・box の px サイズを表し、
    /// どちらも zoom で乗算するのが正しい camera 適用。
    pub def applyCameraScale(transform: Projection.ViewTransform,
                             ds: List[GameEngine.Drawable]): List[GameEngine.Drawable] =
        // mask はクアッドのローカル px なので zoom で一緒に伸ばす（伸ばさないと型抜きの形だけ
        // 等倍のまま置き去りになる）。空（＝大半）のときは mask を触らない。
        List.map(d -> {
            let DrawCmd.Drawable.Drawable(_tex, _px, _py, sx, sy, _rot,
                                          _cr, _cg, _cb, _a, _cen,
                                          _uox, _uoy, _usx, _usy, _z,
                                          _style, _clip, _blend, mask, _sq) = d;
            let zoomed: Vec2.Vec2 = {x = sx * transform#scale#x, y = sy * transform#scale#y};
            if (List.isEmpty(mask))
                DrawCmd.withScale(zoomed, d)
            else
                DrawCmd.withScaleAndMask(zoomed,
                    mask |> List.map(poly -> poly |> List.map(v ->
                        ({ x = v#x * transform#scale#x, y = v#y * transform#scale#y }: Vec2.Vec2))), d)
        }, ds)

    /// 1 アイテム → 複数 Drawable（ボタン等は呼び側で複数アイテムにする）。
    /// Clipped は中身を変換してから clip 矩形を刻む（入れ子は交差 — draw を通さない直呼びでも clip が効く）。
    pub def toDrawables(item: Item, pos: Vec2.Vec2): List[GameEngine.Drawable] =
        match item {
            case Item.Sprite(s) =>
                Render.Internal.Extract.spriteDrawable(s#texture, s#tint, s#alpha, s#scale, s#rotation,
                               s#centered, s#flipH, s#flipV, s#sourceRect, s#zIndex, s#blend,
                               s#maskPolys, s#squashY, pos) :: Nil
            case Item.Text(t) =>
                Render.Internal.Extract.textDrawables(t#text, t#fontAtlas, t#fontSize, t#tint, t#alpha, t#rotation, t#zIndex, t#wrapWidth, pos)
            case Item.Box(b) =>
                Render.Internal.Extract.boxDrawable(b#size, b#color, b#alpha, b#rotation, b#style, b#zIndex, b#blend, pos) :: Nil
            case Item.Poly(_) =>
                bug!("Render.toDrawables: Poly は Drawable にならない（draw が PolygonRenderCmd へ振り分ける）")
            case Item.Shader(s) =>
                // GL の無い経路（SoftRaster / F8 注釈）向けの代表色ベタ塗り。本物のシェーダーは
                // Platform.Draw2d.drawSurface が別チャンネルで描くので、ここは「面がそこにある」ことだけ残す。
                // 置き場所は drawShaders と同じ pos（scaledAllAround などで動いた後の at）。
                Render.Internal.Extract.boxDrawable(s#rect#size, ShaderDoc.representativeColor(s#spec), s#alpha, 0.0, None,
                            s#zIndex, s#blend, pos) :: Nil
            case Item.Scene3d(sc) =>
                // 3D を知らない道（drawWith だけの描き出し）向け。場面の何も描かれない所に下の 2D が
                // 透けて見えるより、「ここに場面がある」と分かる暗い矩形の方が取り違えない。
                Render.Internal.Extract.boxDrawable(sc#size, Render.Internal.Extract.scene3dStandIn(), 1.0, 0.0, None, sc#zIndex, DrawCmd.BlendMode.Normal, pos) :: Nil
            case Item.MultiMesh2d(g) =>
                Render.Internal.Extract.multiMeshPlainOrBug(g, pos)
            case Item.Clipped(c) =>
                toDrawables(c#inner, pos)
                    |> List.map(d -> DrawCmd.withClip(Render.Internal.Extract.mergeClip(c#rect, DrawCmd.clipOf(d)), d))
        }

    // 読む所ごとに式が違っても、同じ範囲なら 1 枚に写せる。

    // flip は base scale に符号を“乗算”（engine spriteToDrawable と同じ）。centered は素通し。
    // region=Some は テクスチャの寸法（Platform.GpuResources.getTextureInfo）が要るので今回未対応＝loud に落とす（部分関数を残さない）。

}
