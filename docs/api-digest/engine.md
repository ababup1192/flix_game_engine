<!-- engine v0.154.0 / 生成: 2026-12-28 -->
<!-- 生成物: bin/fge api-digest が作る。手で編集しない（make api-digest で作り直す） -->

# API ダイジェスト — engine

`engine/src` 配下の `pub def` / `pub enum` / `pub type alias` の一覧。索引は [api-digest.md](../api-digest.md)。

## AnimationClip3d — `engine/src/scene3d/AnimationClip3d.flix`
- キーフレームの間のつなぎ方。Linear = 2 つの値の間をなめらかにつなぐ（回転は球面の上で）・Step = 次のキーフレームまで前の値のまま。
  `pub enum Interpolation with Eq { case Linear case Step }`
- どの欄を動かすか。値の幅は Translation・Scale が 3、Rotation が 4（x, y, z, w）。
  `pub enum Path with Eq { case Translation case Rotation case Scale }`
- 1 本の欄。joint = スキンの中の番号・times = キーフレームの秒（増える順）・values = 時刻ごとに幅の数だけ並べた値。
  `pub type alias Channel = { joint = Int32, path = Path, times = Vector[Float64], values = Vector[Float64], interpolation = Interpolation }`
- `pub type alias AnimationClip3d = ClipData`
- 欄の列から作る。times が増える順でない・values の数が times の数 × 幅でない・joint が負の欄は Err。
  `pub def make(name: String, channels: List[Channel]): Result[String, AnimationClip3d]`
- `pub def name(c: AnimationClip3d): String`
- 全部の欄の最後のキーフレームの時刻（欄が無ければ 0）。
  `pub def duration(c: AnimationClip3d): Float64`
- 時刻 t（秒）の局所の姿勢（ジョイントの数だけ）。loop が真なら t を duration で回し（duration が 0 なら 0）、偽なら最後のキーフレームで止める。
  `pub def sample(skin: Skin3d.Skin3d, clip: AnimationClip3d, t: Float64, loop: Bool): Vector[Skin3d.JointPose]`

## Arc — `engine/src/render2d/Arc.flix`
- 全周 = 2π（ラジアン）。全周リングの endAngle 既定や、比率→角度の換算に使う。
  `pub def tau(): Float64`
- 半径・太さ・開始/終了角を指定して円弧を生成する（alpha=1.0 不透明、segments 既定）。
  `pub def make(radius: Float64, width: Float64, startAngle: Float64, endAngle: Float64, color: Color): Arc`
- 全周リング（startAngle=0, endAngle=2π）を生成するショートカット。背景の輪などに使う。
  `pub def ring(radius: Float64, width: Float64, color: Color): Arc`
- 埋め込んだ Transform 部品を取り出す
  `pub def transform(arc: Arc): Transform`
- Transform 部品に関数を適用して差し替える
  `pub def mapTransform(f: Transform -> Transform \ ef, arc: Arc): Arc \ ef`
- 埋め込んだ Visual 部品を取り出す
  `pub def visual(arc: Arc): Visual`
- Visual 部品に関数を適用して差し替える
  `pub def mapVisual(f: Visual -> Visual \ ef, arc: Arc): Arc \ ef`
- `pub def getRadius(arc: Arc): Float64`
- `pub def setRadius(radius: Float64, arc: Arc): Arc`
- `pub def getWidth(arc: Arc): Float64`
- `pub def setWidth(width: Float64, arc: Arc): Arc`
- `pub def getEndAngle(arc: Arc): Float64`
- 円弧の終了角を更新する。クールダウンは `setEndAngle(start + 2π*ratio)` を毎フレーム呼ぶ。
  `pub def setEndAngle(endAngle: Float64, arc: Arc): Arc`
- `pub def getSegments(arc: Arc): Int32`
- 分割数を設定する。1 未満は 1 にクランプ（state と描画を一致させる）。
  `pub def setSegments(segments: Int32, arc: Arc): Arc`
- `pub def getAlpha(arc: Arc): Float64`
- `pub def setAlpha(alpha: Float64, arc: Arc): Arc`
- スクリーン px の塗り潰しコマンド列に変換する。`screenPos` は描画原点
  `pub def toRenderCmds(screenPos: Vec2.Vec2, scaleVec: Vec2.Vec2, arc: Arc): List[GameEngine.PolygonRenderCmd]`

## AudioStreamPlayer — `engine/src/render2d/AudioStreamPlayer.flix`
- デフォルト値で AudioStreamPlayer を生成する
  `pub def make(stream: String): AudioStreamPlayer`
- 指定した名前のオーディオを再生する（先頭から再生し直す）
  `pub def play(name: String): Unit \ GameEngine.Audio`
- 指定した名前のオーディオを停止する
  `pub def stop(name: String): Unit \ GameEngine.Audio`
- 指定した名前のオーディオの音量（gain）を 0.0〜1.0 で設定する。
  `pub def setVolume(name: String, volume: Float64): Unit \ GameEngine.Audio`
- 指定した名前のオーディオの高さ（再生速度）を変える。1.0 = 元のまま・
  `pub def setPitch(name: String, pitch: Float64): Unit \ GameEngine.Audio`
- 指定した名前のオーディオの loop フラグ (AL_LOOPING) を実行時に切り替える。
  `pub def setLooping(name: String, loop: Bool): Unit \ GameEngine.Audio`
- enum が保持する設定を一括反映する。volume → looping → (autoplay なら play) を順に適用する。
  `pub def applyAttach(player: AudioStreamPlayer): Unit \ GameEngine.Audio`

## AudioUtil — `engine/src/core/AudioUtil.flix`
- `pub def alFormatMono8(): Int32`
- `pub def alFormatMono16(): Int32`
- `pub def alFormatStereo8(): Int32`
- `pub def alFormatStereo16(): Int32`
- チャンネル数（1=モノラル/2=ステレオ）とビット数から、再生に使う音声形式を選ぶ。
  `pub def alFormat(channels: Int32, bitsPerSample: Int32): Int32`
- Find the byte offset of the "data" chunk in WAV byte data.
  `pub def findDataChunkOffset(getByte: Int32 -> Int8 \ ef, getInt32LE: Int32 -> Int32 \ ef, limit: Int32, offset: Int32): Option[Int32] \ ef`
- WAV の中の名前 a b c d（4 文字の ASCII。"smpl" なら 115 109 112 108）のチャンクの位置を探す。
  `pub def findChunkOffset(a: Int8, b: Int8, c: Int8, d: Int8, getByte: Int32 -> Int8 \ ef, getInt32LE: Int32 -> Int32 \ ef, limit: Int32, offset: Int32): Option[Int32] \ ef`
- WAV の形式（"fmt " チャンク）: (チャンネル数, サンプルレート, 1 サンプルのビット数)。
  `pub def formatOf(getByte: Int32 -> Int8 \ ef, getInt32LE: Int32 -> Int32 \ ef, limit: Int32): Option[(Int32, Int32, Int32)] \ ef`
- data の長さ（バイト）から、サンプルの組の数（1 組 = 全チャンネルの 1 サンプルずつ）を数える。
  `pub def framesOf(dataSize: Int32, channels: Int32, bitsPerSample: Int32): Int32`
- WAV のループ点（"smpl" チャンクの最初のループ）。返すのは (頭, 終わり) のサンプル番号で、
  `pub def loopPointsOf(getByte: Int32 -> Int8 \ ef, getInt32LE: Int32 -> Int32 \ ef, limit: Int32): Option[(Int32, Int32)] \ ef`

## BackgroundLoad — `engine/src/platform/BackgroundLoad.flix`
- 鍵（場面の名前など）ごとに読む物の組。
  `pub type alias Group[r: Type, a: Type] = { name = String, keys = List[String], pathsOf = String -> List[String], read = String -> r \ Fs.FileRead, decode = r -> Result[String, a] \ IO, costMs = Float64 }`
- 待ちの表（鍵ごとの状態）。ゲームは resources 側に置く。
  `pub type alias Pending = { group = String, states = Map[String, LoadProgress.LoadState], sentPriority = List[String], costMs = Float64, idleSinceMs = Float64 }`
- 鍵の並びが使えるか（Godot の load_threaded_get_status）。判定するだけで待たない。
  `pub enum Readiness with Eq, ToString { case Ready case Waiting case GaveUp(String) }`
- 起動の読み込み: 道が全部起動の素材（Loaded）の鍵は read を順に・decode を並列に回し、残りは待ちの表に載せる
  `pub def start(group: Group[r, a]): (Map[String, Result[String, a]], Pending) \ {Fs.FileRead, IO, LoadProgress}`
- 鍵 1 つの状態。表に無い鍵は Failed（綴りの誤りを待ち続けにしない）。
  `pub def stateOf(key: String, pending: Pending): LoadProgress.LoadState`
- 鍵を解いて使える形になったか。
  `pub def isLoaded(key: String, pending: Pending): Bool`
- keys が使えるか。waited = 待ち始めてからの秒・limit = 待つ上限の秒（超えたらその素材なしで進む）。
  `pub def readiness(keys: List[String], pending: Pending, waited: Float64, limit: Float64): Readiness`
- 名前の並びが使えるか（ゲームが自分で待つ時の判定。App のループの待ちと同じ数え方）。
  `pub def readinessOfNames(names: List[String], missing: Set[String], gaveUp: Set[String], waited: Float64, limit: Float64): Readiness`

## BootFont — `engine/src/render2d/BootFont.flix`
- フォントの登録名。ゲームが project.json で付ける名前と衝突しない綴りにしてある。
  `pub def name(): String`
- テクスチャ名は "font_" で始めない。始めると描画側が SDF 距離場として塗ってしまうが、
  `pub def textureName(): String`
- `pub def logoTextureName(): String`
- ロゴの一辺（px）。
  `pub def logoSide(): Int32`
- Text.make / Text.measure がそのまま使えるフォントアトラス。
  `pub def atlas(): FontAtlas`
- フォントアトラスの画素（ARGB・行優先）。字は白、地は透明。
  `pub def pixelsArgb(): Vector[Int32]`
- ロゴの画素（ARGB・行優先）。色票の番号を 4bit で 1 画素持っている。
  `pub def logoArgb(): Vector[Int32]`

## BootFontData — `engine/src/render2d/BootFontData.flix`
- アトラスの一辺。Text の表示サイズ計算がアトラスを正方と決め打つので正方。
  `pub def side(): Int32`
- 生成ピクセル高さ。この大きさで出すとドットが 1:1 で揃う。
  `pub def fontSize(): Float64`
- `pub def ascent(): Float64`
- `pub def descent(): Float64`
- `pub def lineGap(): Float64`
- 字の高さ（アトラス上の 1 マスの縦）。
  `pub def cellH(): Int32`
- 1 字 14 桁: 文字番号(4) 左(3) 上(3) 幅(2) 送り幅(2)。すべて 16 進。
  `pub def glyphsHex(): String`
- アトラスの 1bit 画素。行優先・上位ビットが左・16 進 2 桁 = 1 バイト。
  `pub def bitsHex(): List[String]`
- ロゴの一辺。
  `pub def logoSide(): Int32`
- ロゴの色票。1 色 8 桁 rrggbbaa。先頭は透明。
  `pub def logoPaletteHex(): String`
- ロゴの画素。色票の番号を 4bit で 1 画素、上位が左。
  `pub def logoHex(): List[String]`

## Camera — `engine/src/render2d/drawable/Camera.flix`
- 指定位置を画面中央に映すカメラを作る（zoom = (1, 1) 等倍）。
  `pub def make(position: Vec2.Vec2): Camera`
- 埋め込んだ Transform 部品を取り出す
  `pub def transform(camera: Camera): Transform`
- Transform 部品に関数を適用して差し替える
  `pub def mapTransform(f: Transform -> Transform \ ef, camera: Camera): Camera \ ef`
- ズーム倍率を取得する
  `pub def getZoom(camera: Camera): Vec2.Vec2`
- ズーム倍率を設定する
  `pub def setZoom(zoom: Vec2.Vec2, camera: Camera): Camera`
- カメラから ViewTransform（world → screen 変換）を作る。
  `pub def viewTransformOf(camera: Camera, center: Vec2.Vec2, viewport: {viewportWidth = Float64, viewportHeight = Float64}): Projection.ViewTransform`

## Camera3d — `engine/src/scene3d/Camera3d.flix`
- eye = 目の位置・yaw / pitch = 向き（ラジアン。座標の約束はファイルの頭）・fovY = 縦の画角（ラジアン）・near / far = 写す奥行きの範囲。
  `pub type alias Camera3d = { eye = Vec3.Vec3, yaw = Float64, pitch = Float64, fovY = Float64, near = Float64, far = Float64, lensShift = Vec2.Vec2, roll = Float64 }`
- 目の位置 eye から yaw・pitch の向きを見るカメラ（near 0.1・far 100・lensShift 0・roll 0）。
  `pub def camera(eye: Vec3.Vec3, yaw: Float64, pitch: Float64, fovY: Float64): Camera3d`
- レンズシフトが 0 か（0 の時は 0 の式を通らず、前と同じ値の行列を返すために使う）。
  `pub def hasLensShift(c: Camera3d): Bool`
- 画面の真ん中の画素を通る向き（長さ 1）。レンズシフトが 0 なら forward と同じ。
  `pub def centerRayDirection(c: Camera3d, aspect: Float64): Vec3.Vec3`
- 見ている向き（長さ 1）。
  `pub def forward(c: Camera3d): Vec3.Vec3`
- 画面の右の向き（長さ 1）。roll があれば forward のまわりに回した向き。
  `pub def right(c: Camera3d): Vec3.Vec3`
- 画面の上の向き（長さ 1）。roll があれば forward のまわりに回した向き。
  `pub def up(c: Camera3d): Vec3.Vec3`
- world → GL の目の座標（右手系・−Z を見る）。左手系の前の向きを −Z へ写すので Z が反転する。
  `pub def viewMatrix(c: Camera3d): Mat4.Mat4`
- GL の透視の行列（右手系の目の座標 → clip。奥行きは near で −1・far で +1）。aspect = 幅 / 高さ。
  `pub def projectionMatrix(c: Camera3d, aspect: Float64): Mat4.Mat4`
- このカメラに写る範囲（視錐台）。aspect = 幅 / 高さ。光や羽虫をゲームの側で間引く・数える時に使う
  `pub def frustum(c: Camera3d, aspect: Float64): Frustum.Frustum`
- 目から見ている向き（forward）へ伸びるレイ（レンズシフトが 0 なら画面の真ん中・クロスヘアの先。シフトのあるカメラの画面の真ん中は centerRayDirection）。`Ray3d.pickNearest` で見ている物を引く。
  `pub def forwardRay(c: Camera3d): Ray3d.Ray3d`
- 描き物の中の点 p（左上が 0・y は下へ増える px。size = 描き物の大きさ）を通って目から伸びるレイ（worldToScreen の逆）。
  `pub def screenPointToRay(c: Camera3d, size: Vec2.Vec2, p: Vec2.Vec2): Ray3d.Ray3d`
- 3D の点が描き物の中のどこに写るか（左上が 0・y は下へ増える px）。near より手前と目の後ろは None。
  `pub def worldToScreen(c: Camera3d, size: Vec2.Vec2, p: Vec3.Vec3): Option[Vec2.Vec2]`

## CanvasLayer — `engine/src/render2d/CanvasLayer.flix`
- レイヤー間の z-index ストライド。
  `pub def layerStride(): Int32`

## Cine3d — `engine/src/scene3d/Cine3d.flix`
- `pub type alias Pose = { eye = Vec3.Vec3, focus = Vec3.Vec3, fov = Float64, roll = Float64 }`
- `pub def ease(a: Float64, b: Float64, t: Float64): Float64`
- `pub def mix(a: Vec3.Vec3, b: Vec3.Vec3, k: Float64): Vec3.Vec3`
- `pub def blend(a: Pose, b: Pose, k: Float64): Pose`
- 振幅はラジアン。衝撃の前と終了後は必ず 0。
  `pub def impulse(elapsed: Float64, duration: Float64, amount: Float64): Float64`
- `pub def camera(p: Pose, shake: Float64): Camera3d.Camera3d`
- 単位長の形の始点を a、終点を b に置く。太さは X と Y に等しく掛ける。
  `pub def span(a: Vec3.Vec3, b: Vec3.Vec3, width: Float64): Mat4.Mat4`

## CollisionShape2D — `engine/src/physics2d/CollisionShape2D.flix`
- 2 つの形状が重なっているか判定する。
  `pub def checkOverlap(posA: Vec2.Vec2, shapeA: CollisionShape2D, posB: Vec2.Vec2, shapeB: CollisionShape2D): Bool`
- カプセルの軸線分の両端点を返す。
  `pub def capsuleSegment(pos: Vec2.Vec2, radius: Float64, height: Float64, vertical: Bool): (Vec2.Vec2, Vec2.Vec2)`
- 点から線分への最短距離の二乗を返す。
  `pub def pointToSegmentDistSq(point: Vec2.Vec2, segA: Vec2.Vec2, segB: Vec2.Vec2): Float64`
- 二つの線分間の最短距離の二乗を返す。
  `pub def segmentToSegmentDistSq(a1: Vec2.Vec2, a2: Vec2.Vec2, b1: Vec2.Vec2, b2: Vec2.Vec2): Float64`
- 坂の 3 頂点を返す（pos は外接箱の中心・y は下向き正）。
  `pub def slopeVertices(pos: Vec2.Vec2, size: Vec2.Vec2, riseRight: Bool): (Vec2.Vec2, Vec2.Vec2, Vec2.Vec2)`
- 線分上で点 p に最も近い点を返す。
  `pub def closestPointOnSegment(p: Vec2.Vec2, segA: Vec2.Vec2, segB: Vec2.Vec2): Vec2.Vec2`
- 2 つの形状の重なりを解消する変位ベクトルを返す。
  `pub def resolveOverlap(posA: Vec2.Vec2, shapeA: CollisionShape2D, posB: Vec2.Vec2, shapeB: CollisionShape2D): Option[Vec2.Vec2]`
- 点が多角形の内部にあるか。交差数の偶奇で判定するので凹んだ形でも正しい。
  `pub def pointInPolygon(p: Vec2.Vec2, polyPos: Vec2.Vec2, points: List[Vec2.Vec2]): Bool`
- ローカル頂点列の外接箱。外接箱近似のペアと事前の足切りに使う。
  `pub def polygonBounds(points: List[Vec2.Vec2]): Rect2.Rect2`
- 頂点列が多角形として成立するか検証する。壊れていれば平易な日本語の理由を返す。
  `pub def validatePolygonPoints(points: List[Vec2.Vec2]): Result[String, Unit]`

## CollisionShape3d — `engine/src/scene3d/CollisionShape3d.flix`
- 向きのある箱。center = 真ん中・ax / ay / az = 3 本の向き（長さ 1・互いに直角）・half = 各向きの半分の長さ（0 以上）。
  `pub type alias Box3d = { center = Vec3.Vec3, ax = Vec3.Vec3, ay = Vec3.Vec3, az = Vec3.Vec3, half = Vec3.Vec3 }`
- 球。center = 真ん中・radius = 半径。
  `pub type alias Sphere3d = { center = Vec3.Vec3, radius = Float64 }`
- 縦に立てたカプセル。feet = 下の端の点・radius = 半径・height = 全体の高さ（両端の半球を含む。2 × radius より低い時は球 1 つ）。
  `pub type alias Capsule3d = { feet = Vec3.Vec3, radius = Float64, height = Float64 }`
- 軸にそろった箱（真ん中 center・各向きの半分の長さ half。負の値は正に直す）。
  `pub def box3d(center: Vec3.Vec3, half: Vec3.Vec3): Box3d`
- 形の座標の箱 bounds を world で写した向きのある箱。軸ごとの倍率は half に入れる。
  `pub def boxOfBounds(world: Mat4.Mat4, bounds: Mesh3d.Bounds): Box3d`
- glTF のノード 1 つの当たり判定の箱（node#localBounds を node#world で写す）。
  `pub def boxOfNode(node: Model3d.ModelNode): Option[Box3d]`
- ノードの列の箱（mesh の無いノードは飛ばす・並びはノードの順）。
  `pub def boxesOfNodes(nodes: List[Model3d.ModelNode]): List[Box3d]`
- 形 mesh（形の座標）の軸にそろった境界を world で写した箱。頂点の無い形と NaN・無限大は None。
  `pub def boxOfMesh(mesh: Mesh3d.Mesh3d, world: Mat4.Mat4): Option[Box3d]`
- 箱 b を行列 m で写した箱（蝶番のまわりに回す扉の板）。倍率とせん断の扱いは boxOfBounds と同じ。
  `pub def transformBox(m: Mat4.Mat4, b: Box3d): Box3d`
- 箱の全部の数が有限か。
  `pub def isFinite(b: Box3d): Bool`
- 箱の 8 つの角（world）。
  `pub def cornersOfBox(b: Box3d): List[Vec3.Vec3]`
- 箱 b の中で点 p に一番近い点（p が中なら p）。
  `pub def closestPoint(b: Box3d, p: Vec3.Vec3): Vec3.Vec3`
- 球（真ん中 center・半径 radius）が箱 b に食い込んでいる深さ（m。食い込んでいなければ 0）。
  `pub def sphereDepth(b: Box3d, center: Vec3.Vec3, radius: Float64): Float64`
- カプセルを近似する球の真ん中（下から上へ）。間は radius 以下で、両端は半球の真ん中。
  `pub def sphereCentersOf(c: Capsule3d): List[Vec3.Vec3]`
- カプセル capsule が箱 b に食い込んでいる深さ（m。0 なら触れていない）。
  `pub def penetration(b: Box3d, capsule: Capsule3d): Float64`
- 球（真ん中 center・半径 radius）を箱 b の外へ出す水平のずれ（y は 0）。重なっていなければ None。
  `pub def pushOutHorizontal(b: Box3d, center: Vec3.Vec3, radius: Float64): Option[Vec3.Vec3]`
- 箱の列の 12 本の辺を細い角柱にした線の形（場面に重ねても中が見える）。`Scene3d.meshInstance(m, Mat4.identity())` で置く。
  `pub def debugMesh(boxes: List[Box3d], color: Color): Mesh3d.Mesh3d`

## CollisionWorld3d — `engine/src/scene3d/CollisionWorld3d.flix`
- `pub type alias CollisionWorld3d = WorldData`
- cellSize が 0 以下・NaN・無限大の時に使う 1 マスの幅（m）。
  `pub def defaultCellSize(): Float64`
- 箱の無い集まり（扉など動く箱だけで歩かせる時）。
  `pub def empty(): CollisionWorld3d`
- 箱の列を xz の格子（1 マスの幅 cellSize m）に入れた集まり。並びはそのまま保つ（押し出しは並びの順に足すので答えが並びで決まる）。
  `pub def build(cellSize: Float64, boxes: List[CollisionShape3d.Box3d]): CollisionWorld3d`
- 集まりの全部の箱（build の並び）。
  `pub def boxes(w: CollisionWorld3d): List[CollisionShape3d.Box3d]`
- 点 point（y は使わない）から水平に reach m の四角の範囲に、水平の広がりが掛かる箱（build の並びの順・重複なし）。
  `pub def boxesNear(w: CollisionWorld3d, point: Vec3.Vec3, reach: Float64): List[CollisionShape3d.Box3d]`

## Color — `engine/src/core/Color.flix`
- 0〜1 の 3 つ組から色を作る。
  `pub def rgb(r: Float64, g: Float64, b: Float64): Color`
- 0〜255 の 3 つ組から色を作る。色見本（パレット表）は 255 段階で配られるので、
  `pub def rgb8(r: Int32, g: Int32, b: Int32): Color`
- "#rrggbb"（先頭の # は省略可）から色を作る。6 桁の 16 進でなければ None。
  `pub def hex(text: String): Option[Color]`
- 色を "#rrggbb" の文字列にする（hex の逆）。0〜1 の外へ出た値は端で止め、
  `pub def toHex(color: Color): String`
- 2 色の間を t（0〜1）で混ぜる。lighten（白へ）/ darken（黒へ）が「片方が決め打ち」
  `pub def mix(a: Color, b: Color, t: Float64): Color`
- 3 チャンネルを組にして取り出す。Color は record なので **そのままでは比べられない**
  `pub def channels(color: Color): (Float64, Float64, Float64)`
- 色を白へamountだけ近づける。通常は0から1を渡し、範囲外は補正しない。
  `pub def lighten(color: Color, amount: Float64): Color`
- 色を黒へamountだけ近づける。通常は0から1を渡し、範囲外は補正しない。
  `pub def darken(color: Color, amount: Float64): Color`
- 暖色（黄寄り）へ amount だけ近づける。lighten と対で使う。
  `pub def warm(color: Color, amount: Float64): Color`
- 寒色（青寄り）へ amount だけ近づける（warm の対）。影の側に使う。
  `pub def cool(color: Color, amount: Float64): Color`
- 目に映る明るさ（0〜1）。3 チャンネルの平均で採らないのは、人の目が緑にいちばん
  `pub def brightness(color: Color): Float64`
- HSV から色を作る。h は色相（1 周 = 1.0・0 = 赤・範囲外は折り返し）、s は鮮やかさ、
  `pub def hsv(spec: {h = Float64, s = Float64, v = Float64}): Color`

## ContentCache — `engine/src/core/ContentCache.flix`
- キャッシュの置き場。外からは fresh で作り、loadOrBuild に渡すだけ。
  `pub type alias Cache[a] = CacheData[a]`
- 空の置き場を作る。
  `pub def fresh(): Cache[a] \ IO`
- params ごとに、前回 build がファイルから受け取った物と今のディスクが同じなら前の値を返し、違えば build で作り直す。
  `pub def loadOrBuild(cache: Cache[a], params: String, extraFiles: List[String], build: Unit -> a \ ef): a \ (ef - Fs.FileRead) + Fs.FileRead + IO`
- loadOrBuild に加えて、build の中の Fs.FileTest（exists 系）と Fs.DirList（一覧）も記録する。
  `pub def loadOrBuildWithDirs(cache: Cache[a], params: String, extraFiles: List[String], build: Unit -> a \ ef): a \ (ef - Fs.FileRead - Fs.FileTest - Fs.DirList) + Fs.FileRead + Fs.FileTest + Fs.DirList + IO`

## ContentHash — `engine/src/core/ContentHash.flix`
- 何も混ぜていない鍵。
  `pub def start(): Int64`
- 鍵 h へ 64 bit の語 word を 1 つ強く混ぜる（ShaderDoc の材質の鍵も同じ混ぜ方）。
  `pub def combine(word: Int64, h: Int64): Int64`
- FNV-1a の 1 段（x 全体を 1 度に混ぜる）。散らしが弱いので、最後に finalize を通して使う。
  `pub def fnv1aStep(h: Int64, x: Int64): Int64`
- murmur3 の finalizer（最後の数ビットまで散らす）。
  `pub def finalize(h: Int64): Int64`
- 字 s（長さと UTF-16 の並び）を混ぜる。
  `pub def combineString(s: String, h: Int64): Int64`
- 数の並び v（長さと値のビット）を混ぜる。
  `pub def combineInt32s(v: Vector[Int32], h: Int64): Int64`
- 数の並び v（長さと値のビット）を混ぜる。
  `pub def combineInt16s(v: Vector[Int16], h: Int64): Int64`
- 浮動小数の並び v（長さと値のビット。NaN は 1 つのビットにまとめ、-0.0 と 0.0 は分ける）を混ぜる。
  `pub def combineFloat64s(v: Vector[Float64], h: Int64): Int64`
- a と b が同じ並びか（同じ値の並びなら比べずに真）。
  `pub def isSameInt32s(a: Vector[Int32], b: Vector[Int32]): Bool`
- a と b が同じ並びか（同じ値の並びなら比べずに真）。
  `pub def isSameInt16s(a: Vector[Int16], b: Vector[Int16]): Bool`
- a と b のビットが同じ並びか（NaN は 1 つのビットにまとめ、-0.0 と 0.0 は分ける。同じ値の並びなら比べずに真）。
  `pub def isSameFloat64s(a: Vector[Float64], b: Vector[Float64]): Bool`
- 鍵の 16 進の字（いつも 16 字）。
  `pub def toHex(h: Int64): String`

## Curve3d — `engine/src/scene3d/Curve3d.flix`
- `pub enum Shape { case Torus({radius = Float64, thickness = Float64, segments = Int32, sides = Int32}) case Tube({path = Vector[Vec3.Vec3], radius = Float64, sides = Int32}) case Sweep({path = Vector[Vec3.Vec3], section = Vector[Vec2.Vec2], up = Vec3.Vec3}) case Loft({sections = Vector[Vector[Vec3.Vec3]]}) case Lathe({profile = Vector[Vec2.Vec2], segments = Int32}) case RoundedBox({size = Vec3.Vec3, radius = Float64, steps = Int32}) }`
- 不正な寸法、退化、反転する経路、131072 頂点を超える分割は Err。自己交差の検出はしない。
  `pub def build(shape: Shape, color: Color): Result[String, Mesh3d.Mesh3d]`

## Decal3d — `engine/src/scene3d/Decal3d.flix`
- 貼る 1 枚。
  `pub type alias Decal = { material = Scene3d.Material3d, center = Vec3.Vec3, normal = Vec3.Vec3, size = Vec3.Vec3, rotation = Float64, uvRect = Rect2.Rect2, angleCutoff = Float64, offset = Option[Float64] }`
- 既定値のデカール（size 1 × 1 × 0.5・rotation 0・uvRect は絵の全部・angleCutoff 70 度・offset は幅と高さの短い方の 1%）。
  `pub def decal(material: Scene3d.Material3d, center: Vec3.Vec3, normal: Vec3.Vec3): Decal`
- 動体用の柔らかい接地影。読み込み時に 1 回作り、毎コマ床面の行列と濃さ（0〜1）を渡す。
  `pub def contactShadow(): (Mat4.Mat4, Float64) -> Scene3d.Instance3d`
- デカールの列を的（targets）に貼った板の置いた物の列（高い・毎コマ呼ばない）。
  `pub def buildInstances(decals: List[Decal], targets: List[Scene3d.Instance3d]): List[Scene3d.Instance3d]`

## Display — `engine/src/platform/Display.flix`
- 端末の区分。Ren'Py の screen variant（small / medium / large）に合わせた 3 つ
  `pub enum SizeClass with Eq, Order, ToString { case Small case Medium case Large }`
- pointer の種類（ブラウザの PointerEvent.pointerType と同じ分け方。ペンは Mouse に入れる）。
  `pub enum PointerKind with Eq, ToString { case Mouse case Touch }`
- 起動の時に選んだ design の向き（持ち方ではない）。縦の指定（project.json の web.portraitDesign）を持つゲームを
  `pub enum Orientation with Eq, ToString { case Landscape case Portrait }`
- design の大きさの形から向きを決める（高さが幅より大きい時だけ Portrait）。
  `pub def orientationOf(design: Vec2.Vec2): Orientation`
- size = 描き先（ウィンドウ・canvas）の大きさ（論理 px。ブラウザは CSS px・mac は point）。
  `pub type alias Display = { size = Vec2.Vec2, scaleFactor = Float64, designScale = Float64, pointer = PointerKind, sizeClass = SizeClass, orientation = Orientation }`
- 窓の無い所（ヘッドレスの描き出し・当たりを取る View の木・テスト）とデスクトップ版の既定:
  `pub def desktop(design: Vec2.Vec2): Display`
- 縦に持ったスマホの画面の大きさ（CSS px）の既定。デスクトップで縦を確かめる起動（FLIX_GE_PORTRAIT=1）と、
  `pub def defaultPortraitView(): Vec2.Vec2`
- 窓の無い所で「縦に持ったスマホ」を表す既定（縦の画面の描き出し・テスト）: Small・Touch・大きさは view（CSS px）・
  `pub def phonePortrait(view: Vec2.Vec2, design: Vec2.Vec2): Display`
- 区分の決め方。主な pointer が指でなければ Large。指なら、画面の短い辺（論理 px）が 600 未満で Small・それ以上で Medium
  `pub def sizeClassOf(coarsePointer: Bool, shortSide: Float64): SizeClass`

## Dither — `engine/src/core/Dither.flix`
- 4×4 の Bayer のしきい値（(行列の値 + 0.5) ÷ 16 で 1/32〜31/32）。上の行が y = 0。4 画素の周期。
  `pub def bayer4(x: Int32, y: Int32): Float64`
- 8×8 の Bayer のしきい値（(行列の値 + 0.5) ÷ 64）。8 画素の周期。
  `pub def bayer8(x: Int32, y: Int32): Float64`
- ならしに使う Bayer 行列の大きさ（Bayer4 = 4 画素周期・Bayer8 = 8 画素周期でなめらか）。
  `pub enum BayerSize { case Bayer4 case Bayer8 }`
- 0..1 の値 v（範囲の外は端に寄せる）を levels 段（2 以上）のどれかに丸めた段の番号（0〜levels − 1）。
  `pub def toLevels(v: Float64, levels: Int32, size: BayerSize, x: Int32, y: Int32): Int32`
- palette（ARGB）のうち color（ARGB）に一番近い色。近さは RGB の差の 2 乗の和（alpha は見ない）で、同じ近さなら先の色。
  `pub def nearest(palette: Vector[Int32], color: Int32): Int32`

## DrawCmd — `engine/src/core/DrawCmd.flix`
- ピクセルの重ね方（ブレンドモード）。
  `pub enum BlendMode with Eq, Order, ToString { case Normal case Add case Multiply }`
- 角丸＋枠線スタイル。`DrawCmd.DrawableSpec.style = Some(..)` かつ texture="" のとき、
  `pub enum BoxStyle with Eq, ToString { case BoxStyle( Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Int32, Float64, Float64, Float64, Float64, Float64 ) }`
- BoxStyle の全フィールドを名前で持つレコード（`makeStyle` の入力・`styleToSpec` の出力）。
  `pub type alias BoxStyleSpec = { cornerRadius = Float64, borderWidth = Float64, borderColor = Color, borderAlpha = Float64, stripeColor = Color, stripeAlpha = Float64, stripeWidth = Float64, stripePeriod = Float64, stripeDir = Int32, checkerColor = Color, checkerAlpha = Float64, checkerCell = Float64 }`
- 名前付きで安全に組む入口（テスト・部分上書き・めったに呼ばれない構築用）。
  `pub def makeStyle(spec: BoxStyleSpec): BoxStyle`
- 毎フレーム大量に通る変換用の入口。Color は値のまま受けて中で r, g, b に展開する。
  `pub def styleFromParts(cornerRadius: Float64, borderWidth: Float64, borderColor: Color, borderAlpha: Float64, stripeColor: Color, stripeAlpha: Float64, stripeWidth: Float64, stripePeriod: Float64, stripeDir: Int32, checkerColor: Color, checkerAlpha: Float64, checkerCell: Float64): BoxStyle`
- 字の層 1 枚ぶん（LayerStyle を掛けた字が、字の数 × 層の数だけ通る入口）。
  `pub def glyphLayer(texture: String, position: Vec2.Vec2, scale: Vec2.Vec2, rotation: Float64, color: Color, alpha: Float64, gm: TextLayout.GlyphMetrics, zIndex: Int32, blend: BlendMode, layer: LayerRef): Drawable`
- 全フィールドを名前付きレコードへ展開する（部分更新と、めったに呼ばれない経路の
  `pub def styleToSpec(st: BoxStyle): BoxStyleSpec`
- 何も飾らない素の BoxStyle（枠・縞・市松すべて無効）。色系は塗りと同じ base を入れておく。
  `pub def defaultStyle(base: Color): BoxStyle`
- 枠線の太さ（px）だけ読む（バックエンドのはみ出し見積もり用）。
  `pub def borderWidthOf(st: BoxStyle): Float64`
- 角丸半径を差し替える。
  `pub def withCornerRadius(radius: Float64, st: BoxStyle): BoxStyle`
- 枠線（色・太さ・濃さ）を差し替える。
  `pub def withBorder(color: Color, width: Float64, alpha: Float64, st: BoxStyle): BoxStyle`
- 縞（色・濃さ・幅・周期・向き）を差し替える。
  `pub def withStripe(color: Color, alpha: Float64, width: Float64, period: Float64, dir: Int32, st: BoxStyle): BoxStyle`
- 市松（色・濃さ・セル一辺）を差し替える。
  `pub def withChecker(color: Color, alpha: Float64, cell: Float64, st: BoxStyle): BoxStyle`
- 枠・縞・市松の 3 つの色を f で写す（濃さ・幅・周期・セルはそのまま）。
  `pub def mapColors(f: Color -> Color, st: BoxStyle): BoxStyle`
- px の長さを持つフィールド（角丸・枠線幅・縞の幅と周期・市松のセル）を一括で factor 倍する。
  `pub def scalePx(factor: Float64, st: BoxStyle): BoxStyle`
- clip 矩形（design px・スクリーン空間）を出力ピクセルの整数矩形 (x0, y0, x1, y1) へ写す
  `pub def clipPixels(scale: {scaleX = Float64, scaleY = Float64}, clip: Rect2.Rect2): (Int32, Int32, Int32, Int32)`
- 重ね方（LayerStyle）の 1 層を描く四角が持つ値。NoLayer = ふつうに描く。
  `pub enum LayerRef { case NoLayer case GlyphLayer(GlyphFrame, Float64, Float64) }`
- 1 行の字が共有する値。長さと位置はどれも GlyphLayer の x・y と同じ座標の px。
  `pub type alias GlyphFrame = { row = Vector[Float64], pxPerUv = Float64, range = Float64, line = Rect2.Rect2, glyphTop = Float64, glyphBottom = Float64, block = Rect2.Rect2, cut = Vec2.Vec2 }`
- 層の値を数の並びへ開く（比べる・ハッシュを取る用）。NoLayer は空。
  `pub def layerNumbers(layer: LayerRef): List[Float64]`
- スプライト 1 つ分の描画命令（zIndex 順にソートして描画される）。
  `pub enum Drawable { case Drawable( String, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Float64, Bool, Float64, Float64, Float64, Float64, Int32, Option[BoxStyle], Option[Rect2.Rect2], BlendMode, List[List[Vec2.Vec2]], Float64, LayerRef ) }`
- `pub def eq(a: Drawable, b: Drawable): Bool`
- `pub def toString(d: Drawable): String`
- Drawable の全フィールドを名前で持つレコード（`make` の入力・`toSpec` の出力）。
  `pub type alias DrawableSpec = { texture = String, position = Vec2.Vec2, scale = Vec2.Vec2, rotation = Float64, color = Color, alpha = Float64, centered = Bool, uvOffset = Vec2.Vec2, uvScale = Vec2.Vec2, zIndex = Int32, style = Option[BoxStyle], clip = Option[Rect2.Rect2], blend = BlendMode, mask = List[List[Vec2.Vec2]], squashY = Float64 }`
- 名前付きで安全に組む入口（テスト・部分上書き・めったに呼ばれない構築用）。
  `pub def make(spec: DrawableSpec): Drawable`
- 毎フレーム大量に通る変換用の入口。`make` の spec レコードを作らないのは、
  `pub def fromParts(texture: String, position: Vec2.Vec2, scale: Vec2.Vec2, rotation: Float64, color: Color, alpha: Float64, centered: Bool, uvOffset: Vec2.Vec2, uvScale: Vec2.Vec2, zIndex: Int32, style: Option[BoxStyle], clip: Option[Rect2.Rect2], blend: BlendMode, mask: List[List[Vec2.Vec2]]): Drawable`
- 全フィールドを名前付きレコードへ展開する（部分更新と、めったに呼ばれない経路の
  `pub def toSpec(d: Drawable): DrawableSpec`
- `pub def textureOf(d: Drawable): String`
- `pub def positionOf(d: Drawable): Vec2.Vec2`
- `pub def scaleOf(d: Drawable): Vec2.Vec2`
- `pub def rotationOf(d: Drawable): Float64`
- `pub def colorOf(d: Drawable): Color`
- `pub def alphaOf(d: Drawable): Float64`
- `pub def zIndexOf(d: Drawable): Int32`
- `pub def styleOf(d: Drawable): Option[BoxStyle]`
- `pub def clipOf(d: Drawable): Option[Rect2.Rect2]`
- `pub def blendOf(d: Drawable): BlendMode`
- `pub def maskOf(d: Drawable): List[List[Vec2.Vec2]]`
- `pub def squashYOf(d: Drawable): Float64`
- clip 矩形を差し替える。
  `pub def withClip(clip: Option[Rect2.Rect2], d: Drawable): Drawable`
- alpha を差し替える（字を薄める Render.fade の Text 用）。
  `pub def withAlpha(alpha: Float64, d: Drawable): Drawable`
- color と zIndex を差し替える（テキストの文字色・重なり順の上書き用）。
  `pub def withTintAndZIndex(color: Color, zIndex: Int32, d: Drawable): Drawable`
- scale を差し替える。
  `pub def withScale(scale: Vec2.Vec2, d: Drawable): Drawable`
- scale と mask を一緒に差し替える（カメラの zoom は型抜きの形にも掛ける必要がある）。
  `pub def withScaleAndMask(scale: Vec2.Vec2, mask: List[List[Vec2.Vec2]], d: Drawable): Drawable`
- position と rotation を一緒に差し替える（グリフを文字列の置き場所のまわりに回す用）。
  `pub def withPositionAndRotation(position: Vec2.Vec2, rotation: Float64, d: Drawable): Drawable`
- 重ね方の層の値を取り出す。
  `pub def layerOf(d: Drawable): LayerRef`
- squashY（回した後の縦のつぶし率）を差し替える。
  `pub def withSquashY(squashY: Float64, d: Drawable): Drawable`
- uvOffset と uvScale を一緒に差し替える（レンダーターゲットの上下反転用）。
  `pub def withUv(uvOffset: Vec2.Vec2, uvScale: Vec2.Vec2, d: Drawable): Drawable`
- タイルマップ 1 タイル分のインスタンスデータ。tilemap loader が組み立て、
  `pub type alias TileInstance = { px = Vec2.Vec2, uvOff = Vec2.Vec2, uvSc = Vec2.Vec2, alpha = Float64, tint = Color }`
- タイルマップのインスタンス描画命令（1 draw call で全タイル）。
  `pub type alias TileMapRenderCmd = { textureName = String, tileSize = Float64, position = Vec2.Vec2, tileScale = Vec2.Vec2, color = Color, zIndex = Int32, tileVaoId = GpuHandle.TileVao, tileCount = Int32 }`
- 頂点 1 つぶんの色と濃さ。`PolygonRenderCmd#grad` が頂点列と同じ順で持つ。
  `pub type alias VertexTint = { color = Color, alpha = Float64 }`
- 展開済みの色つき頂点（位置＋色＋濃さ）。バックエンドが三角形の中で線形に混ぜる単位。
  `pub type alias GradVertex = { pos = Vec2.Vec2, color = Color, alpha = Float64 }`
- 凸多角形の塗り潰し命令。vertices はスクリーン px に変換済みの頂点列を渡す。
  `pub type alias PolygonRenderCmd = { vertices = List[Vec2.Vec2], color = Color, alpha = Float64, zIndex = Int32, clip = Option[Rect2.Rect2], blend = BlendMode, grad = Option[List[VertexTint]], triangles = Option[Vector[Int32]], texture = Option[PolyTexture] }`
- 2D メッシュのマスク参照チャンネル（RGB 3 チャンネル運用）。
  `pub enum MaskChannel with Eq, Order, ToString { case Red case Green case Blue }`
- 2D メッシュのマスクの向き（Normal = マスク内を残す / Inverted = マスク外を残す）。
  `pub enum MaskMode with Eq, Order, ToString { case Normal case Inverted }`
- 2D メッシュへ適用するソフトマスク（マスク Pass の指定タイル・チャンネルを参照して出力 α に掛ける）。
  `pub type alias PolyAlphaMask = { texture = String, uvRect = Rect2.Rect2, channel = MaskChannel, mode = MaskMode }`
- 多角形に貼る絵。uvs は vertices と同じ長さ・同じ順で、絵の左上を (0, 0)・右下を (1, 1) にした位置。
  `pub type alias PolyTexture = { name = String, uvs = List[Vec2.Vec2], alphaOnly = Bool, alphaMask = Option[PolyAlphaMask] }`
- 既定の絵つき多角形テクスチャ（マスク無し・通常色）。
  `pub def polyTexture(name: String, uvs: List[Vec2.Vec2]): PolyTexture`
- 絵つきの多角形の三角形の列（頂点と uv の組）。割り方は polygonTriangles と同じ（triangles があればそれ・無ければ耳切り）。
  `pub def texturedTriangles(p: PolygonRenderCmd): List[((Vec2.Vec2, Vec2.Vec2), (Vec2.Vec2, Vec2.Vec2), (Vec2.Vec2, Vec2.Vec2))]`
- 単色の多角形の三角形の列（覚えた割り方があれば耳切りを通らない）。GL と SoftRaster が同じ割り方を見る口。
  `pub def polygonTriangles(p: PolygonRenderCmd): List[(Vec2.Vec2, Vec2.Vec2, Vec2.Vec2)]`
- 宣言シェーダーの面 1 枚ぶんの描画依頼（Platform.Draw2d.drawSurface に渡す）。
  `pub type alias SurfaceRenderCmd = { program = GpuHandle.ShaderProgram, texReads = List[(String, ShaderDoc.FilterMode)], rect = Rect2.Rect2, mask = List[List[Vec2.Vec2]], time = Float64, zIndex = Int32, blend = BlendMode, alpha = Float64, params = List[Float64] }`
- MultiMesh2d の群れ 1 つぶんの描画依頼（Platform.Draw2d.drawMultiMesh2d に渡す）。ゲームは書かない（App の描く道が作る）。
  `pub type alias MultiMesh2dRenderCmd = { mesh = MultiMesh2d.MultiMesh2d, texture = String, uvOffset = Vec2.Vec2, uvScale = Vec2.Vec2, regionSize = Option[Vec2.Vec2], textureSize = Option[Vec2.Vec2], tint = Option[Color], alpha = Float64, blend = BlendMode, zIndex = Int32, position = Vec2.Vec2, scale = Float64, rotation = Float64, clip = Option[Rect2.Rect2] }`
- grad つき多角形を「色つき頂点の三角形列」に展開する。GL と SoftRaster が同じ
  `pub def gradTriangles(p: PolygonRenderCmd): List[(GradVertex, GradVertex, GradVertex)]`
- 静的多角形バッファのキャッシュキー。ゲームは「静的な中身を決める全入力」
  `pub type alias StaticKey = String`
- 1 フレームぶんの静的レイヤー 1 つの描画依頼。`renderCommands` の第 4 チャンネルに id ごとに並べて載せる。
  `pub type alias StaticLayerCmd = { id = String, key = StaticKey, polys = Unit -> List[PolygonRenderCmd], viewOffset = Vec2.Vec2, viewScale = Vec2.Vec2, halfDesign = Vec2.Vec2 }`
- エンジン内部でキャッシュした 1 レンジの目次（バックエンドだけが使う）。
  `pub type alias StaticPolyMeta = { first = Int32, count = Int32, blend = BlendMode, clip = Option[Rect2.Rect2], zIndex = Int32 }`

## Duration — `engine/src/core/Duration.flix`
- 内部表現は秒。`Of` という単一コンストラクタでラップすることで
  `pub enum Duration with Eq, ToString { case Of(Float64) }`
- 0 秒。「まだ何も経過していない」「カウントダウン完了」などの基準値。
  `pub def zero(): Duration`
- 秒単位で生成。`1.5 |> Duration.seconds` のようにパイプで書ける。
  `pub def seconds(value: Float64): Duration`
- ミリ秒単位で生成。`500 |> Duration.millis` で 0.5 秒。
  `pub def millis(value: Int32): Duration`
- 「N フレーム分の時間」を fps 想定で生成。
  `pub def frames(c: {count = Int32}, f: {fps = Int32}): Duration`
- 秒単位の Float64 に戻す。Tween の lerp 計算など Float64 が必要な末端でだけ使う。
  `pub def toSeconds(duration: Duration): Float64`
- 2 つの時間を足す。`elapsed + delta` のように経過を伸ばす用途。
  `pub def add(a: Duration, b: Duration): Duration`
- `a - b` を返す。負になり得る（カウントダウン用）。
  `pub def sub(a: Duration, b: Duration): Duration`
- `a - b` を 0 でクランプして返す。Timer の timeLeft 減算など、
  `pub def subClampedToZero(a: Duration, b: Duration): Duration`
- Float64 倍する。`lifetime * speedScale` のような縮尺調整用。
  `pub def scale(duration: Duration, factor: Float64): Duration`
- `Duration / Float64` の除算。「lifetime / 個数 = 1 個あたりの間隔」のような計算用。
  `pub def divBy(duration: Duration, divisor: Float64): Duration`
- 経過時間 / 総時間 の進度を 0.0..1.0 に **クランプして** 返す。
  `pub def ratio(elapsed: Duration, total: Duration): Float64`
- 残り時間が尽きたか（<= 0）。Timer のカウントダウン終了判定に使う。
  `pub def isExpired(duration: Duration): Bool`
- 正の長さを持つか（> 0）。「まだ動いている tween か」等の判定に使う。
  `pub def isPositive(duration: Duration): Bool`

## EngineSentinel.Marker — `engine/src/core/EngineSentinel/Marker.flix`
- `pub enum Marker { case M }`

## FontMetrics — `engine/src/core/FontMetrics.flix`
- 字の種類の高さの区分。Cap は大文字・Digit は数字・Cjk は漢字。
  `pub enum SpanKind with Eq { case Cap, case Digit, case Cjk }`
- `pub type alias FontMetrics = FontMetricsValue`
- 全ての字が 1 em の仮の表（フォントを読まないテストと、読めなかった時の代わり）。
  `pub def fixedEm(): FontMetrics`
- TTF / OTF の head・hhea・hmtx・cmap（format 4 と 12）を読む。字の四角は loca と glyf があるフォントだけ読む。
  `pub def parse(bytes: Vector[Int8]): Result[String, FontMetrics]`
- .fontmetrics の形へ書く。続いた符号位置で送りが同じ所を（前との空き・字の数・送り）の 1 組にまとめる。
  `pub def encode(m: FontMetrics): Vector[Int8]`
- encode の逆。
  `pub def decode(bytes: Vector[Int8]): Result[String, FontMetrics]`
- TTF / OTF を読む（デスクトップと画面なし）。
  `pub def load(path: String): Result[String, FontMetrics] \ Fs.FileRead`
- 書き出した .fontmetrics を読む（TTF を持たないブラウザ版）。
  `pub def loadBaked(path: String): Result[String, FontMetrics] \ Fs.FileRead`
- text を size で 1 行に描く時の幅。字が無い所は 1 em。
  `pub def widthOf(text: String, size: Float64, m: FontMetrics): Float64`
- text の start から end の手前までの幅（切り出さずに測る）。
  `pub def widthOfRange(text: String, start: Int32, end: Int32, size: Float64, m: FontMetrics): Float64`
- 数字（0〜9）を一番広い数字の幅で数える widthOf。
  `pub def tabularWidthOf(text: String, size: Float64, m: FontMetrics): Float64`
- tabularWidthOf と同じ数え方の widthOfRange。
  `pub def tabularWidthOfRange(text: String, start: Int32, end: Int32, size: Float64, m: FontMetrics): Float64`
- tabularWidthOf と同じ数え方で、1 字ずつの置く位置を返す。x は行の左端から字を描き始める所
  `pub def tabularPlacementsOf(text: String, size: Float64, m: FontMetrics): List[{ text = String, x = Float64, advance = Float64 }]`
- その字の絵が在るか（無い字も幅は 1 em 取る）。
  `pub def hasGlyph(codePoint: Int32, m: FontMetrics): Bool`
- size の時の上下の高さ。descent は下向きが負（TTF の hhea のまま）で、行の高さは ascent - descent + lineGap。
  `pub def verticalOf(size: Float64, m: FontMetrics): { ascent = Float64, descent = Float64, lineGap = Float64 }`
- 字ごとの四角を持っているか（持たないフォントは inkRectOf と spanOf が行の箱で答える）。
  `pub def hasGlyphBoxes(m: FontMetrics): Bool`
- fixedEm の仮の表か（上下の高さが実物の書体の物でない）。
  `pub def isFixedEm(m: FontMetrics): Bool`
- text を size で 1 行に描いた時に絵がある四角。原点は行の左端と基準の線で、y は下向き（基準の線より上は負）。
  `pub def inkRectOf(text: String, size: Float64, m: FontMetrics): Option[Rect2.Rect2]`
- tabularPlacementsOf の置き方（数字は一番広い数字の幅の中央）で描いた時の inkRectOf。
  `pub def tabularInkRectOf(text: String, size: Float64, m: FontMetrics): Option[Rect2.Rect2]`
- 等幅の数字の枠で、どの数字でも絵が入らない左右の空き。数が変わっても動かない端を作るのに使う。
  `pub def digitMarginsOf(size: Float64, m: FontMetrics): { left = Float64, right = Float64 }`
- 種類ごとの見える上端と下端（基準の線からの px・下向きが正）。見本の字が無い漢字と数字は Cap で、
  `pub def spanOf(kind: SpanKind, size: Float64, m: FontMetrics): { top = Float64, bottom = Float64 }`
- 表の中身の指紋（フォントが替わったかを比べる）。
  `pub def fingerprintOf(m: FontMetrics): Int64`

## FrameDiagnostics — `engine/src/core/FrameDiagnostics.flix`
- 1 コマの診断。時間はナノ秒。
  `pub type alias Diagnostics = { submitNs = Int64, swapNs = Int64, shaderBuilds = List[ShaderBuild], shaderDeletes = Int32, liveShaders = Int32, drawItems = Int32, glyphsAdded = Int32, textureUploads = List[String], gpuNs = Option[Int64], gpuPasses = List[(String, Int64)], draw2dCounts = Draw2dCounts, scene3dCounts = Scene3dCounts }`
- 2D の draw call の数（Diagnostics#draw2dCounts）。
  `pub type alias Draw2dCounts = { drawCalls = Int32, batchBreaks = Draw2dBatchBreaks }`
- 2D の draw call が前の draw call に続けられなかった理由ごとの数。1 つの draw call につき 1 つだけ数える。
  `pub type alias Draw2dBatchBreaks = { target = Int32, kind = Int32, texture = Int32, blend = Int32, clip = Int32, mask = Int32 }`
- 2D を描かないコマの数（全部 0）。
  `pub def emptyDraw2dCounts(): Draw2dCounts`
- 2 コマぶんの数を足す。
  `pub def addDraw2dCounts(a: Draw2dCounts, b: Draw2dCounts): Draw2dCounts`
- 理由の名前と数（Draw2dBatchBreaks の欄の順）。
  `pub def draw2dBreakList(b: Draw2dBatchBreaks): List[(String, Int32)]`
- 理由の名前と数（Scene3dBatchBreaks の欄の順）。
  `pub def scene3dBreakList(b: Scene3dBatchBreaks): List[(String, Int32)]`
- 理由ごとの数を 1 行に（0 の理由は出さない・どれも 0 なら "-"）。breaks = draw2dBreakList か scene3dBreakList。
  `pub def breaksText(breaks: List[(String, Int32)]): String`
- 一番多い理由と数（同じ数なら欄の順で先の物・どれも 0 なら None）。
  `pub def topBreak(breaks: List[(String, Int32)]): Option[(String, Int32)]`
- 3D の場面の数（Diagnostics#scene3dCounts）。
  `pub type alias Scene3dCounts = { instances = Int32, drawn = Int32, drawCalls = Int32, droppedPointLights = Int32, droppedSpotLights = Int32, meshUploads = Int32, meshEvictions = Int32, texture3dUploads = Int32, mipCopies = Int32, materialBuilds = List[ShaderBuild], jointUploads = Int32, targetRebuilds = Int32, cpuPhases = List[(String, Int64)], batchBreaks = Scene3dBatchBreaks, billboardRuns = Int32, billboardImages = Int32, shadowMapsReused = Int32, shadowMapsRedrawn = Int32, shadowPasses = Int32, shadowPassesSkipped = Int32, bakedSlots = Int32, bakedMovingSlots = Int32, remadeMaterials = Int32, remadeGroups = Int32, instanceKinds = InstanceKinds }`
- 置いた物（Scene3dCounts#instances）の内訳。足すと instances になる。
  `pub type alias InstanceKinds = { grouped = Int32, groupedPerFrame = Int32, loose = Int32, looseBatchable = Int32, multiMesh = Int32 }`
- 内訳が全部 0。
  `pub def emptyInstanceKinds(): InstanceKinds`
- 2 つの内訳を足す。
  `pub def addInstanceKinds(a: InstanceKinds, b: InstanceKinds): InstanceKinds`
- 3D の draw call が分かれた理由ごとの数。3D は batch を鍵でまとめてから描くので、draw call 1 つを 1 つの理由に数える（合計は drawCalls）。
  `pub type alias Scene3dBatchBreaks = { shadowPass = Int32, billboard = Int32, sky = Int32, transparent = Int32, lightmap = Int32, skinned = Int32, material = Int32, mesh = Int32 }`
- どの理由も 0。
  `pub def emptyScene3dBatchBreaks(): Scene3dBatchBreaks`
- 2 コマぶんの理由ごとの数を足す。
  `pub def addScene3dBatchBreaks(a: Scene3dBatchBreaks, b: Scene3dBatchBreaks): Scene3dBatchBreaks`
- 3D を描かないコマの数（全部 0）。
  `pub def emptyScene3dCounts(): Scene3dCounts`
- 上げ直した物と捨てた物の数を 1 行に（どれも 0 なら "-"）。並びは Scene3dCounts の欄の順。
  `pub def uploadsText(c: Scene3dCounts): String`
- CPU の区間を 1 行に（ms は小数 2 桁・区間が無ければ "-"）。
  `pub def cpuPhasesText(c: Scene3dCounts): String`
- 2 コマぶんの数を足す（cpuPhases は同じ名前どうしを足し、初めて出た順に並べる）。
  `pub def addScene3dCounts(a: Scene3dCounts, b: Scene3dCounts): Scene3dCounts`
- 作ったシェーダー 1 つ。
  `pub type alias ShaderBuild = { name = String, reason = BuildReason }`
- 作った理由。Changed は同じ名前で中身が違った時で、違う所の抜き書きを持つ。
  `pub enum BuildReason with Eq, ToString { case First case Changed(String) }`
- 何も起きなかったコマ。
  `pub def empty(): Diagnostics`
- 画面の隅に出す数行（ms は小数 2 桁）。描くのはゲームの字の部品（出す所と見た目はゲームが決める）。
  `pub def summaryLines(d: Diagnostics): List[String]`
- d を JSON の字 1 つにする（改行なし・時間は ms の小数 2 桁・測れない GPU の時間は null）。
  `pub def toJson(d: Diagnostics): String`
- 鍵と、すでに JSON の字になっている値の組から { } を作る。
  `pub def jsonObject(fields: List[(String, String)]): String`
- `pub def jsonArray(items: List[String]): String`
- s を JSON の字（" で囲む）にする。
  `pub def jsonString(s: String): String`

## Frustum — `engine/src/scene3d/Frustum.flix`
- `pub type alias Frustum = FrustumData`
- clip の行列（projectionMatrix × viewMatrix）の行から 6 つの面を取り出す（左・右・下・上・near・far）。
  `pub def ofClipMatrix(clip: Mat4.Mat4): Frustum`
- 形の座標の箱（min・max）を world で写した物が、視錐台に掛かりうるか。8 つの角が 1 つの面の外に全部あれば偽。
  `pub def intersectsBox(f: Frustum, min: Vec3.Vec3, max: Vec3.Vec3, world: Mat4.Mat4): Bool`
- 中心 center・半径 radius の球が、視錐台に掛かりうるか。
  `pub def intersectsSphere(f: Frustum, center: Vec3.Vec3, radius: Float64): Bool`
- 中心 center・半径 radius の球が視錐台の中へ入っている度合い（0〜1）。6 つの面の「球が面の内側へ入っている長さ ÷ 直径」の一番小さい物。
  `pub def sphereInsideRatio(f: Frustum, center: Vec3.Vec3, radius: Float64): Float64`
- 点 p が視錐台の中か（面の上は中）。
  `pub def containsPoint(f: Frustum, p: Vec3.Vec3): Bool`

## GameEngine — `engine/src/platform/GameEngine.flix`
- テクスチャアセットのマニフェストエントリ
  `pub type alias TextureEntry = { name = String, path = String, hasAlpha = Bool }`
- フォントアセットのマニフェストエントリ
  `pub type alias FontEntry = { name = String, path = String, fontSize = Float64, effectRange = Option[Float64], antialias = Bool }`
- サウンドアセットのマニフェストエントリ
  `pub type alias AudioEntry = { name = String, path = String, looping = Bool }`
- サウンドの論理名 → OpenAL ソース ID
  `pub type alias AudioRegistry = Map[String, Int32]`
- テクスチャ情報: GPU ハンドル + 元画像サイズ
  `pub type alias TextureInfo = { id = GpuHandle.TextureId, width = Float64, height = Float64 }`
- テクスチャの論理名 → TextureInfo
  `pub type alias TextureRegistry = Map[String, TextureInfo]`
- エンジン初期化に必要な設定
  `pub type alias EngineConfig = { rootDir = String, glyphs = String, designWidth = Int32, designHeight = Int32, windowWidth = Int32, windowHeight = Int32, title = String, textureManifest = List[TextureEntry], fontManifest = List[FontEntry], soundManifest = List[AudioEntry], clearColor = Color, maxDeltaTime = Float64, scene3dTextureBudgetMB = Int32, scene3dTextureBudgetCount = Int32 }`
- 3D の場面の絵を GPU に持つ量の上限の既定（MB）。
  `pub def defaultScene3dTextureBudgetMB(): Int32`
- 3D の場面の絵を GPU に持つ枚数の上限の既定。
  `pub def defaultScene3dTextureBudgetCount(): Int32`
- 角丸＋枠線スタイル。共有の描画命令型 `DrawCmd.BoxStyle`。
  `pub type alias BoxStyle = DrawCmd.BoxStyle`
- スプライト 1 つ分の描画命令。renderCommands ハンドラに渡す共有型 `DrawCmd.Drawable`。
  `pub type alias Drawable = DrawCmd.Drawable`
- タイルマップのインスタンス描画命令。共有型 `DrawCmd.TileMapRenderCmd`。
  `pub type alias TileMapRenderCmd = DrawCmd.TileMapRenderCmd`
- 凸多角形の塗り潰し命令。共有型 `DrawCmd.PolygonRenderCmd`。
  `pub type alias PolygonRenderCmd = DrawCmd.PolygonRenderCmd`
- 静的多角形バッファのキャッシュキー。共有型 `DrawCmd.StaticKey`。
  `pub type alias StaticKey = DrawCmd.StaticKey`
- 静的レイヤー描画依頼。共有型 `DrawCmd.StaticLayerCmd`。
  `pub type alias StaticLayerCmd = DrawCmd.StaticLayerCmd`
- 注釈 1 件の書き出し依頼。ゲーム画面の気になる場所を矩形で囲んだとき、
  `pub type alias AnnotationRequest = { frame = Int64, rect = Rect2.Rect2, json = String, readmeBody = String, worldDump = String }`
- タイルマップ 1 タイル分のインスタンスデータ。共有型 `DrawCmd.TileInstance`。
  `pub type alias TileInstance = DrawCmd.TileInstance`
- `pub def toDrawables(item: n, globalPos: Vec2.Vec2): List[Drawable] \ Platform.GpuResources } pub enum Key with Eq, Order, ToString { case A case B case C case D case E case F case G case H case I case J case K case L case M case N case O case P case Q case R case S case T case U case V case W case X case Y case Z case Digit0 case Digit1 case Digit2 case Digit3 case Digit4 case Digit5 case Digit6 case Digit7 case Digit8 case Digit9 case Up case Down case Left case Right case Enter case Space case Escape case Tab case Backspace case Insert case Delete case PageUp case PageDown`
- キーボードキー。
  `pub enum Key with Eq, Order, ToString { case A case B case C case D case E case F case G case H case I case J case K case L case M case N case O case P case Q case R case S case T case U case V case W case X case Y case Z case Digit0 case Digit1 case Digit2 case Digit3 case Digit4 case Digit5 case Digit6 case Digit7 case Digit8 case Digit9 case Up case Down case Left case Right case Enter case Space case Escape case Tab case Backspace case Insert case Delete case PageUp case PageDown case Home case End case CapsLock case F1 case F2 case F3 case F4 case F5 case F6 case F7 case F8 case F9 case F10 case F11 case F12 case Apostrophe case Comma case Minus case Period case Slash case Semicolon case Equal case LeftBracket case Backslash case RightBracket case GraveAccent case LeftShift case LeftCtrl case LeftAlt case LeftSuper case RightShift case RightCtrl case RightAlt case RightSuper case Menu case Numpad0 case Numpad1 case Numpad2 case Numpad3 case Numpad4 case Numpad5 case Numpad6 case Numpad7 case Numpad8 case Numpad9 case NumpadDecimal case NumpadDivide case NumpadMultiply case NumpadSubtract case NumpadAdd case NumpadEnter case NumpadEqual }`
- Key の全バリアント。InputEvent などのイベント駆動入力で
  `pub def allKeys(): List[Key]`
- マウスボタン
  `pub enum MouseButton with Eq, Order, ToString { case Left case Right case Middle }`
- MouseButton の全バリアント。InputEvent でマウス押下/離脱の
  `pub def allMouseButtons(): List[MouseButton]`
- マウスカーソル形状（エディタのリサイズハンドルなどで切り替える）。
  `pub enum Cursor with Eq, ToString { case Default case Crosshair case HResize case VResize case AllResize case Rotate case NWResize case NEResize case SWResize case SEResize }`
- オーディオエフェクト: サウンドの再生・停止・音量・ループ
  `pub eff Audio`
- 指定した名前のサウンドを先頭から再生する
  `pub eff Audio { def playAudio(name: String): Unit }`
- 指定した名前のサウンドを停止する
  `pub eff Audio { def stopAudio(name: String): Unit }`
- 指定した名前のサウンドの音量（gain）を 0.0〜1.0 で設定する
  `pub eff Audio { def setVolume(name: String, volume: Float64): Unit }`
- 指定した名前のサウンドの高さ（再生速度）を実行時に変える。1.0 = 元のまま・
  `pub eff Audio { def setPitch(name: String, pitch: Float64): Unit }`
- 指定した名前のサウンドの AL_LOOPING を実行時に切り替える。
  `pub eff Audio { def setLooping(name: String, loop: Bool): Unit }`
- 全サウンド共通のマスター音量（全体つまみ）を 0.0〜1.0 で設定する。範囲外はクランプ。
  `pub eff Audio { def setMasterVolume(gain: Float64): Unit }`
- すでに登録してある名前の音を、path のファイルから読み直して差し替える。
  `pub eff Audio { def reloadAudio(name: String, path: String): Unit }`
- 指定した名前のサウンドの高い音を削る（ローパス）。gainHF は高い音の残り具合 0.0〜1.0
  `pub eff Audio { def setLowpass(name: String, gainHF: Float64): Unit }`
- 指定した名前のサウンドの長さ（秒）。知らない名前は 0.0。
  `pub eff Audio { def audioSeconds(name: String): Float64 }`

## GamepadMap — `engine/src/platform/GamepadMap.flix`
- パッドの入力 1 つ。ボタンは Xbox 配置の名前（Back は Select / View、Start は Menu の物）。
  `pub enum PadInput with Eq, Order, ToString { case DirUp case DirDown case DirLeft case DirRight case A case B case X case Y case LeftBumper case Back case Start }`
- つないだパッドの機種。案内に出すボタンの絵や、Steam Input を通っているかの判断に使う。
  `pub enum PadKind with Eq, ToString { case Generic case Steam case Unknown }`
- キーとパッドの入力の対応表。**1 ボタン = 1 キー**。
  `pub def table(): List[(Key, PadInput)]`
- table をキーで引く形。1 フレームに全キーを引くので Map にしておく。
  `pub def byKey(): Map[Key, PadInput]`
- GLFW の joystick の GUID（SDL の形の 32 字の 16 進）とパッドの名前から機種を決める。
  `pub def kindOf(guid: String, name: String): PadKind`
- USB のベンダー（数・0 は分からない）とパッドの名前から機種を決める。SDL3 で読む時の形。
  `pub def kindOfVendor(vendor: Int32, name: String): PadKind`
- スティックの生の軸（GLFW・SDL とも右が +・下が +）から、遊び（デッドゾーン）を外した向きと強さを返す。右が +x・上が +y。
  `pub def stickOf(deadzone: Float64, rawX: Float64, rawY: Float64): Vec2.Vec2`
- 小数 4 桁に丸める（-0 は 0 にそろえる）。
  `pub def round4(v: Float64): Float64`
- スティックの遊びの既定（0.18）。
  `pub def defaultDeadzone(): Float64`

## Gltf — `engine/src/scene3d/Gltf.flix`
- 材質の絵の長い辺の上限（px）。baseColor = baseColorTexture と emissiveTexture（同じ色の絵）・normal = normalTexture。
  `pub type alias TextureLimits = { baseColor = Int32, normal = Int32 }`
- 上限なし。ほかの値は { normal = 1024 | Gltf.noTextureLimits() } の形で替える。
  `pub def noTextureLimits(): TextureLimits`
- 読み方の選択肢。limits = 材質の絵の大きさの上限（場面の絵の上限に収める・近くで見ない法線マップを小さくする）・
  `pub type alias LoadOptions = { limits = TextureLimits, pbr = Bool, vertexColors = Bool, occlusion = Bool }`
- 上限なし・metallic・roughness を読まない・COLOR_0 を読まない・AO の絵を読まない。欄を書き替えて使う: `{ vertexColors = true | Gltf.defaultLoadOptions() }`。
  `pub def defaultLoadOptions(): LoadOptions`
- project.json の根の object root の任意キー "gltf" を LoadOptions に読む（ProjectLoader が起動の時に呼ぶ）。無ければ defaultLoadOptions・形が違えば Err。
  `pub def readLoadOptions(root: Map[String, Util.Json.Json]): Result[Util.Json.JsonError, LoadOptions]`
- .glb のバイトから、絵と材質つきで作る。ゲームは Model3d.loader / load / decode を使う（engine のテストと bench が選択肢を直に渡す時の API）。
  `pub def decodeWith(decoder: ImageData.ImageDecoder, options: LoadOptions, key: Option[String], bytes: Vector[Int8]): Result[String, Model3d.Model3d] \ IO`

## GltfMorph — `engine/src/scene3d/GltfMorph.flix`
- 頂点順の xyz 差分。法線を持たないターゲットの normals は全要素ゼロ。
  `pub type alias Target = { positions = Vector[Float64], normals = Vector[Float64] }`
- ロード時に一度だけ作る名前付き差分。描画時は再構築せず名前で引く。
  `pub type alias Targets = Map[String, Target]`
- Model3d.decode と同じ GLB から、primitive 順に名前付きのローカル差分を読む。
  `pub def decode(bytes: Vector[Int8]): Result[String, Vector[Targets]]`

## GpuHandle — `engine/src/core/GpuHandle.flix`
- タイルマップの GPU インスタンスバッファのハンドル（`initTileBuffer` が返す）。
  `pub enum TileVao { case TileVao(Int32) }`
- テクスチャの GPU ハンドル。
  `pub enum TextureId { case TextureId(Int32) }`
- 宣言シェーダー面をコンパイルした GPU プログラムのハンドル（`buildProgram` が返す）。
  `pub enum ShaderProgram { case ShaderProgram(Int32) }`
- Int32 の実体をハンドルに包む（バックエンドが割り当て時に呼ぶ）。
  `pub def wrapTileVao(v: Int32): TileVao`
- ハンドルから Int32 の実体を取り出す（バックエンドが描画時に呼ぶ）。
  `pub def tileVaoInt(h: TileVao): Int32`
- Int32 の実体をハンドルに包む。
  `pub def wrapTextureId(v: Int32): TextureId`
- ハンドルから Int32 の実体を取り出す。
  `pub def textureIdInt(h: TextureId): Int32`
- Int32 の実体をハンドルに包む（バックエンドがコンパイル成功時に呼ぶ）。
  `pub def wrapShaderProgram(v: Int32): ShaderProgram`
- ハンドルから Int32 の実体を取り出す（描画時に使う）。
  `pub def shaderProgramInt(h: ShaderProgram): Int32`

## HashCollisionTest — `engine/src/core/HashCollisionTest.flix`
- FGE_HASH_COLLIDE=1 なら h の下位 4 bit、それ以外は h のまま。
  `pub def maskHash(h: Int64): Int64`

## Hit — `engine/src/scene3d/Hit.flix`
- 当たりの形 1 個。dx/dy は持ち主の位置からのずれ（px）で、錨（中心か足元か）は絵に従う。
  `pub enum HitShape { case CircleH({ dx = Float64, dy = Float64, r = Float64 }) case BoxH({ dx = Float64, dy = Float64, w = Float64, h = Float64 }) }`
- 当たり判定に置く物 1 個。tag は当たったとき返してほしい値（敵そのもの等）。
  `pub type alias Body[a] = { tag = a, pos = Vec2.Vec2, shapes = List[HitShape] }`
- 1対1の判定。posA に置いた shapesA と posB に置いた shapesB がどこかで重なるか。
  `pub def overlaps(posA: Vec2.Vec2, shapesA: List[HitShape], posB: Vec2.Vec2, shapesB: List[HitShape]): Bool`
- pos に置いた shapes に最初に触れている body の tag（無ければ None）。
  `pub def firstHit(pos: Vec2.Vec2, shapes: List[HitShape], bodies: List[Body[a]]): Option[a]`
- pos に置いた shapes に触れている全 body の tag。
  `pub def hits(pos: Vec2.Vec2, shapes: List[HitShape], bodies: List[Body[a]]): List[a]`
- pos に置いた shapes がどれかに触れているか。
  `pub def anyHit(pos: Vec2.Vec2, shapes: List[HitShape], bodies: List[Body[a]]): Bool`
- 宣言した寸法を Physics2D 系の Store に流すための変換。オフセットは呼び側が位置に足す。
  `pub def toCollisionShape(shape: HitShape): (Vec2.Vec2, CollisionShape2D)`

## IdentityCache — `engine/src/core/IdentityCache.flix`
- 参照の鍵 → 答えの 2 世代の控え（fresh で作り、lookup・put・advance だけで触る）。
  `pub type alias IdentityCache = IdentityCacheData`
- `pub def fresh(): IdentityCache \ IO`
- key に控えた答え（1 つ前の世代にあれば今の世代へ移す）。無ければ None。
  `pub def lookup(c: IdentityCache, key: Object): Option[Object] \ IO`
- key の答えを value にする（今の世代に置く）。
  `pub def put(c: IdentityCache, key: Object, value: Object): Unit \ IO`
- 世代を 1 つ進める（1 つ前の世代を捨て、今の世代を 1 つ前にする）。描き手の画面のコマの終わりに 1 回。
  `pub def advance(c: IdentityCache): Unit \ IO`

## Ik3d — `engine/src/scene3d/Ik3d.flix`
- root = 根元（肩・股）/ target = 先を届かせたい点 / upper・lower = 上と下の骨の長さ（負は 0 と読む）/
  `pub type alias TwoBone = { root = Vec3.Vec3, target = Vec3.Vec3, upper = Float64, lower = Float64, bend = Vec3.Vec3, maxExtension = Float64 }`
- 真ん中の関節 mid と先 tip。骨の長さは必ず保つ。
  `pub def solveTwoBone(i: TwoBone): { mid = Vec3.Vec3, tip = Vec3.Vec3 }`

## ImageData — `engine/src/core/ImageData.flix`
- width × height・argb = ARGB（行優先・行 0 が絵の上）。数の食い違いは使う側（Texture3d.fromImage など）が確かめる。
  `pub type alias ImageData = { width = Int32, height = Int32, argb = Vector[Int32] }`
- 機種が自分の側に解いて持つ絵（ブラウザの ImageBitmap）。key = 描き手が GPU へ上げる時に渡す字（同じ key なら同じ画素）。
  `pub type alias PlatformImage = { key = String, width = Int32, height = Int32 }`
- 絵を解く口の組。スレッドをまたいで使える（並列の仕事の中から呼んでよい）。
  `pub type alias ImageDecoder = { decode = Vector[Int8] -> Result[String, ImageData] \ IO, platformImage = String -> Option[PlatformImage] \ IO, versionedKey = String -> Option[String] \ IO, platformImageOfBytes = (String, Vector[Int8]) -> Option[PlatformImage] \ IO }`
- decode だけを持つデコーダー（platformImage・versionedKey・platformImageOfBytes はいつも None）。デスクトップ・画面なし・テストの handler 用。
  `pub def decoderOf(decode: Vector[Int8] -> Result[String, ImageData] \ IO): ImageDecoder`
- 何も解かず、いつも Err を返すデコーダー（絵を読まないテストの handler 用）。
  `pub def failingDecoder(reason: String): ImageDecoder`
- w × h の全画素を f(x, y)（ARGB・x が右・y が下）で決めた絵。コードで作る絵（地形のむら・型紙・ミニマップ）の入口。w か h が 0 以下なら空の絵。
  `pub def generate(w: Int32, h: Int32, f: (Int32, Int32) -> Int32): ImageData`
- w × h を 1 色（ARGB）で塗った絵。w か h が 0 以下なら空の絵。
  `pub def fill(w: Int32, h: Int32, argb: Int32): ImageData`
- 画素 at の ARGB。絵の外は 0（透明な黒）で、PixelBuffer.get と同じ。
  `pub def get(at: {x = Int32, y = Int32}, image: ImageData): Int32`

## InputEvent — `engine/src/render2d/InputEvent.flix`
- 現在押されているキーのセットを取得する（GameEngine.allKeys() を全て走査）
  `pub def currentKeys(): Set[GameEngine.Key] \ Platform.Input`

## JsonCodec — `engine/src/core/JsonCodec.flix`
- JSON object なら中身の Map を、そうでなければ None を返す。
  `pub def expectObject(element: Json): Option[Map[String, Json]]`
- JSON 文字列なら中身を返す。
  `pub def expectString(element: Json): Option[String]`
- JSON 数値を Int32 として取り出す。`BigDecimal -> Float64 -> Int32` の 2 段階の変換。
  `pub def expectInt(element: Json): Option[Int32]`
- JSON 数値を Float64 として取り出す。数値以外は None。
  `pub def expectFloat(element: Json): Option[Float64]`
- JSON 真偽値を取り出す。真偽値以外は None。
  `pub def expectBool(element: Json): Option[Bool]`
- JSON 配列なら中身を、そうでなければ None を返す。
  `pub def expectArray(element: Json): Option[Vector[Json]]`
- object から `key` の値を取り出す。無ければ `'key' is required`。
  `pub def requireKey(key: String, obj: Map[String, Json]): Result[JsonError, Json]`
- object から `key` を Float64 として取り出す。無い・数値でない・有限でないと Err。
  `pub def requireFloat(key: String, obj: Map[String, Json]): Result[JsonError, Float64]`
- object から `key` を Int32 として取り出す。小数は 0 へ切り捨てる（`1.5 → 1`）ので整数かは見ない。
  `pub def requireInt(key: String, obj: Map[String, Json]): Result[JsonError, Int32]`
- object から `key` を String として取り出す。無い・文字列でないと Err。
  `pub def requireString(key: String, obj: Map[String, Json]): Result[JsonError, String]`
- 値（鍵ではなく Json そのもの）が object なら中身を返す。他の require* と違い Map ではなく
  `pub def requireObject(label: String, element: Json): Result[JsonError, Map[String, Json]]`
- 無ければ `fallback`、あって数値でないと Err（`floatOr` は型違いも `fallback` で、ここは断る）。
  `pub def requireFloatOr(key: String, fallback: Float64, obj: Map[String, Json]): Result[JsonError, Float64]`
- `Float64` を `BigDecimal` に。trailing zero 除去で「100」(「100.0」ではなく) として書き出す。
  `pub def floatToBd(value: Float64): BigDecimal`
- `Int32` を `BigDecimal` に。trailing zero 除去で「100」として書き出す。
  `pub def intToBd(value: Int32): BigDecimal`
- `Int32` を JSON 数値へ。`expectInt`・`intOr` で読み戻せる。
  `pub def encodeInt(value: Int32): Json`
- `Float64` を JSON 数値へ。`expectFloat`・`floatOr` で読み戻せる。
  `pub def encodeFloat(value: Float64): Json`
- `String` を JSON 文字列へ。`expectString`・`stringOr` で読み戻せる。
  `pub def encodeString(value: String): Json`
- `Bool` を JSON 真偽値へ。`expectBool`・`boolOr` で読み戻せる。
  `pub def encodeBool(value: Bool): Json`
- (キー, 値) の並びを JSON object へ。同じキーは後ろの物が残る。`expectObject` で読み戻せる。
  `pub def encodeObject(fields: List[(String, Json)]): Json`
- `Map[String, T]` を JSON object として encode する。`encodeEntry` は 1 要素 encoder。
  `pub def encodeStringMap(encodeEntry: t -> Json, entries: Map[String, t]): Json`
- JSON object を `Map[String, T]` として decode する。要素のいずれかが None なら全体 None。
  `pub def decodeStringMap(decodeEntry: Json -> Option[t], element: Json): Option[Map[String, t]]`
- `List[T]` を JSON array として encode する。
  `pub def encodeList(encodeEntry: t -> Json, entries: List[t]): Json`
- JSON array を `List[T]` として decode する。要素のいずれかが None なら全体 None。
  `pub def decodeList(decodeEntry: Json -> Option[t], element: Json): Option[List[t]]`
- `{x: Float, y: Float}` の Vec2 を JSON object に encode する。
  `pub def encodeVec2(vec: Vec2.Vec2): Json`
- JSON object を Vec2 に decode する。x/y どちらか欠落でも 0.0 で補完。
  `pub def decodeVec2(element: Json): Option[Vec2.Vec2]`
- `Option[Json]` を Vec2 に。欠落 / 不正なら `(defaultValue, defaultValue)`。
  `pub def decodeVec2OrDefault(optElement: Option[Json], defaultValue: Float64): Vec2.Vec2`
- object から `key` を Float64 として読む。無い・数値でなければ `fallback`。
  `pub def floatOr(key: String, fallback: Float64, obj: Map[String, Json]): Float64`
- object から `key` を Int32 として読む。無い・整数でなければ `fallback`。
  `pub def intOr(key: String, fallback: Int32, obj: Map[String, Json]): Int32`
- object から `key` を String として読む。無い・文字列でなければ `fallback`。
  `pub def stringOr(key: String, fallback: String, obj: Map[String, Json]): String`
- object から `key` を Bool として読む。無い・真偽値でなければ `fallback`。
  `pub def boolOr(key: String, fallback: Bool, obj: Map[String, Json]): Bool`

## LayerStyle — `engine/src/render2d/LayerStyle.flix`
- 色と濃さ。
  `pub type alias Rgba = { color = Color, alpha = Float64 }`
- 色の段。stops は (0..1 の位置, 色) を小さい順に 2〜6 個（7 個目からは使わない）。
  `pub type alias Ramp = { stops = List[(Float64, Rgba)], direction = Direction, basis = Basis }`
- 色の段が進む向き。Angle は回転数（1 周 = 1.0・0 = 左から右・0.25 = 上から下）。
  `pub enum Direction with Eq, ToString { case Vertical case Horizontal case Angle(Float64) }`
- 色の段の 0 と 1 をどこに置くか。
  `pub enum Basis { case Line case GlyphHeight case Bounds case Fixed(Rect2.Rect2) }`
- 塗り方。Inherit = 掛ける相手が元から持つ色。
  `pub enum Paint { case Inherit case Solid(Rgba) case Gradient(Ramp) }`
- 層 1 つ。Shadow・OuterGlow・Outline は形の外側に出る。Outline の width は、前の縁からでなく形の端から測る。
  `pub enum Layer { case Shadow({ offset = Vec2.Vec2, blur = Float64, spread = Float64, paint = Rgba }) case OuterGlow({ size = Float64, paint = Rgba, blend = DrawCmd.BlendMode }) case Outline({ width = Float64, paint = Paint }) case Fill(Paint) }`
- 描く 1 回ぶん。offset は回した後の画面の向きのずれ。
  `pub type alias Pass = { row = Vector[Float64], offset = Vec2.Vec2, ink = Ink, blend = DrawCmd.BlendMode }`
- 1 回ぶんの色の出どころ。Ramp = 色は row の段が持つ。
  `pub enum Ink { case Base case Flat(Rgba) case Ramp }`
- 層の並び（構築子は of・outlined・shadowed だけ）。
  `pub type alias LayerStyle = StyleData`
- 層を下から順に並べて作る。外側の層（影・光・縁）は Fill より前に書く。
  `pub def of(layers: List[Layer]): LayerStyle`
- 元の色の塗りに、縁を 1 本。
  `pub def outlined(line: Color, width: Float64): LayerStyle`
- 元の色の塗りに、下へ落ちる影と、形を囲む薄い暗がり。絵や明るい地の上でも字が読めるようにする既定。
  `pub def shadowed(): LayerStyle`
- 太さ・ぼかし・ずらしを ratio 倍する（字の大きさと一緒に伸ばす時）。
  `pub def scaledFor(ratio: Float64, s: LayerStyle): LayerStyle`
- 形の外へ出る幅（一番外の層・ずらした分を含む）。
  `pub def outsetOf(s: LayerStyle): Float64`
- 枠に触れてはいけない物が形の外へ出る、辺ごとの幅: 縁と光は全部・影はずらしと広げた分まで（ぼかしの裾は数えない）。
  `pub def outsetsOf(s: LayerStyle): { left = Float64, top = Float64, right = Float64, bottom = Float64 }`
- 塗りの代表の色（読みやすさの検査が見る）。base は掛ける相手の元の色。色の段は平均。
  `pub def fillColorOf(base: Color, s: LayerStyle): Color`
- 全部の層の色を f で写す（濃さ・太さはそのまま）。Inherit は掛ける相手の色なので触らない。
  `pub def mapColors(f: Color -> Color, s: LayerStyle): LayerStyle`
- 塗りを paint に替える（影・光・縁はそのまま）。Fill が何枚あっても 1 枚になる。Fill の無い形（中抜き）は変えない。
  `pub def withFill(paint: Paint, s: LayerStyle): LayerStyle`
- 最初の Fill の手前（影・光・縁）と、そこから上に分ける。何行かの字で、縁を全部の行に敷いてから塗る時に使う。
  `pub def splitAtFill(s: LayerStyle): { outer = LayerStyle, fill = LayerStyle }`
- 描く順の 1 回ぶんの列（engine の描き手だけが読む）。
  `pub def passesOf(s: LayerStyle): List[Pass]`
- row の長さ 1.0 が何 px か（engine の描き手だけが読む）。
  `pub def scaleOf(s: LayerStyle): Float64`
- `pub def kindFill(): Float64`
- `pub def kindOuter(): Float64`
- 色の段の数の上限。
  `pub def maxStops(): Int32`
- 1 行の texel の数の上限（描き手の表の幅）。
  `pub def rowTexels(): Int32`
- 使わなかった物の印（足し合わせる）。色の段が多すぎる・外側の層が Fill の後にある。
  `pub def droppedStops(): Int32`
- `pub def outerAfterFill(): Int32`

## LightModel3d — `engine/src/scene3d/LightModel3d.flix`
- スカラーの値の式。
  `pub enum ScalarExpr with Eq { case Num(Float64) case In(ScalarInput) case LightField(ScalarLightField) case Add(ScalarExpr, ScalarExpr) case Sub(ScalarExpr, ScalarExpr) case Mul(ScalarExpr, ScalarExpr) case Div(ScalarExpr, ScalarExpr) case Max(ScalarExpr, ScalarExpr) case Min(ScalarExpr, ScalarExpr) case Pow(ScalarExpr, ScalarExpr) case Sqrt(ScalarExpr) case InverseSqrt(ScalarExpr) case Clamp01(ScalarExpr) case Smoothstep(ScalarExpr, ScalarExpr, ScalarExpr) case Dot(Vec3Expr, Vec3Expr) case Length(Vec3Expr) case X(Vec3Expr) case Y(Vec3Expr) case Z(Vec3Expr) case Select(Cond, ScalarExpr, ScalarExpr) case Let(String, ScalarExpr, ScalarExpr) case LetVec3(String, Vec3Expr, ScalarExpr) case Ref(String) }`
- vec3 の値の式（色・位置・向き）。成分ごとの計算は x・y・z を同じ式で回す。
  `pub enum Vec3Expr with Eq { case Make(ScalarExpr, ScalarExpr, ScalarExpr) case In(Vec3Input) case LightField(Vec3LightField) case Add(Vec3Expr, Vec3Expr) case Sub(Vec3Expr, Vec3Expr) case Mul(Vec3Expr, Vec3Expr) case Max(Vec3Expr, Vec3Expr) case Min(Vec3Expr, Vec3Expr) case Scale(Vec3Expr, ScalarExpr) case Mix(Vec3Expr, Vec3Expr, ScalarExpr) case SumPoints(Vec3Expr) case SumSpots(Vec3Expr) case Toon(Vec3Expr) case SrgbToLinear(Vec3Expr) case LinearToSrgb(Vec3Expr) case Select(Cond, Vec3Expr, Vec3Expr) case Let(String, Vec3Expr, Vec3Expr) case LetScalar(String, ScalarExpr, Vec3Expr) case Ref(String) }`
- Select の条件。
  `pub enum Cond with Eq { case Greater(ScalarExpr, ScalarExpr) case AtLeast(ScalarExpr, ScalarExpr) case And(Cond, Cond) }`
- 画素ごと・場面ごとのスカラーの入力。
  `pub enum ScalarInput with Eq, Order { case Hemisphere case ShadowLit case SunLit case FogNear case FogFar case SkyCurve case SkySunInnerCos case SkySunOuterCos case SkySunGlowPower case LightmapSrgb case LightmapIntensity case EnvironmentOn case EnvironmentBoxOn case PointShadowLit case PhysicalUnits case InverseUnitsPerMeterSquared case SkyContribution case ScreenAmbientOcclusion case ScreenAmbientOcclusionDirect case MaterialOcclusion }`
- 画素ごと・場面ごとの vec3 の入力。
  `pub enum Vec3Input with Eq, Order { case Position case Normal case Eye case Ambient case LightmapColor case Color case FogColor case SkyDirection case SkyZenith case SkyHorizon case SkyGround case SkySunDirection case SkySunDisk case SkySunGlow case Albedo case Light case MetallicRoughness case EnvironmentColor case EnvironmentBoxMin case EnvironmentBoxMax case EnvironmentBoxCenter case SunDirection case SunColor case IrradianceSh(Int32) case ScreenReflectionColor case ScreenReflectionKeep }`
- 光のループの中で読めるスカラーの欄。
  `pub enum ScalarLightField with Eq { case RangeSquared case OuterCos case InnerCos }`
- 光のループの中で読める vec3 の欄。
  `pub enum Vec3LightField with Eq { case Position case Color case Direction }`
- 木の変種（Unity の shader variant に当たる）。pointShadows = 点光源の光に影の割合（ScalarInput.PointShadowLit）を掛けるか・
  `pub type alias LightVariant = { pointShadows = Bool, lightUnits = Option[Scene3d.LightUnits], skyIrradiance = Bool, ambientOcclusion = Bool, materialOcclusion = Bool, screenReflections = Bool }`
- 点光源の影なし・Legacy の変種（lightingModel() などと同じ木）。
  `pub def legacyVariant(): LightVariant`
- CPU の描き手が回す変種（点光源の影の割合を読み・光の量の読み方を入力で選ぶ・景色の拡散の光は SkyContribution が 0 なら ambient のまま・
  `pub def cpuVariant(): LightVariant`
- 場面 scene に使う GPU の変種（pointShadows が Some なら影の割合を読む・光の量の読み方は場面のまま。materialOcclusion は材質のプログラムが足す）。
  `pub def variantOf(scene: Scene3d.Scene3dCmd): LightVariant`
- lightmap の無い面に当たる光（ファイルの頭の light）。
  `pub def lightingModel(): Vec3Expr`
- 変種 v の lightingModel。
  `pub def lightingModelFor(v: LightVariant): Vec3Expr`
- 薄い面では直接光の拡散成分だけに透過を加える。
  `pub def lightingModelForSheet(v: LightVariant, thin: Bool): Vec3Expr`
- lightmap のある面に当たる光（ambient と hemisphere の代わりにベイクした光を足す）。
  `pub def lightmapLightingModel(): Vec3Expr`
- 変種 v の lightmapLightingModel。
  `pub def lightmapLightingModelFor(v: LightVariant): Vec3Expr`
- 薄い面では直接光の拡散成分だけに透過を加える。
  `pub def lightmapLightingModelForSheet(v: LightVariant, thin: Bool): Vec3Expr`
- 色 Color に距離のかすみを掛けた色。
  `pub def fogModel(): Vec3Expr`
- 向き SkyDirection の空の色（太陽の円盤とにじみを足した後）。
  `pub def skyModel(): Vec3Expr`
- metallic と roughness を持つ材質の、かすみの前の色（式は頭の説明）。入力は Albedo・Light・MetallicRoughness（画素ごと）と、
  `pub def pbrModel(): Vec3Expr`
- 変種 v の pbrModel（Light の入力は同じ変種の lightingModelFor か lightmapLightingModelFor の値）。
  `pub def pbrModelFor(v: LightVariant): Vec3Expr`
- 環境マップを読む向き（長さ 1・world）。入力は Position・Normal・Albedo・Eye・MetallicRoughness（pbrModel と同じ）と箱の 4 つ（EnvironmentBox…・EnvironmentBoxOn）。
  `pub def environmentDirection(): Vec3Expr`
- 向き d（長さ 1）で環境マップ（正距円筒）を読む座標。u = 0.5 + atan2(d.x, −d.z) / 2π・v = 0.5 − asin(d.y) / π（v = 0 が絵の上 = 真上）。
  `pub def environmentUvOf(d: Vec3.Vec3): (Float64, Float64)`
- 環境マップを読む段（roughness × 最後の段。levels = 段の数）。GPU は Render3dShaders.environmentColorAt が同じ式を木で書く。
  `pub def environmentLodOf(roughness: Float64, levels: Int32): Float64`
- 映り込みに使う空の 3 色（線形の量）と curve。場面に空があればその空・無ければ ambient + hemisphere の色（真っ黒にしない）。
  `pub def reflectionSkyOf(scene: Scene3d.Scene3dCmd): { zenith = Color, horizon = Color, ground = Color, curve = Float64 }`
- 空の太陽の値（SkySunDirection・SkySunDisk・SkySunGlow・SkySunInnerCos・SkySunOuterCos・SkySunGlowPower に入れる値）。
  `pub type alias SkySunValues = { toSun = Vec3.Vec3, disk = Color, glow = Color, innerCos = Float64, outerCos = Float64, glowPower = Float64 }`
- 空 sky の太陽の値（空が無い・太陽が無い・向きの長さが 0・円盤もにじみも 0 以下なら描かない値）。GL・WebGPU の uniform と CPU の描き手の引数は、この値を同じに入れる。
  `pub def skySunValuesOf(sky: Option[Scene3d.Sky3d]): SkySunValues`
- 点光源 1 本の欄の数（位置 3・color × intensity 3・range²）。
  `pub def pointStride(): Int32`
- スポット 1 本の欄の数（位置 3・向き 3・外の cos・内の cos・color × intensity 3・range²）。
  `pub def spotStride(): Int32`
- 点光源を 1 本の Vector に並べた物（1 本 = pointStride() 個）。生成した SoftRaster3dLight の点光源の輪が読む。
  `pub def packPointLights(lights: List[Scene3d.PointLight]): Vector[Float64]`
- スポットを 1 本の Vector に並べた物（1 本 = spotStride() 個）。
  `pub def packSpotLights(lights: List[Scene3d.SpotLight]): Vector[Float64]`

## LightModel3d.Codegen — `engine/src/scene3d/LightModel3d/Codegen.flix`
- POM の自己遮蔽を調べる光源を選び、方向 l と点光源の番号 pomIndex を設定する。
  `pub def wgslPomLightSelection(): String`
- 生成する CPU の光の関数が呼ぶ engine_tools の名前（影の地図の型と、地図・スポットの並びの位置・world の点 → 影の割合の関数）。
  `pub type alias CpuHooks = { shadowType = String, shadowFunction = String, countLitFunction = String }`
- 生成した CPU の光の関数（engine_tools の gen/SoftRaster3dLight.flix）のソースの全部（engine の開発用。ゲームは使わない）。
  `pub def generateFlix(hooks: CpuHooks): String`
- 生成器のエッジケース（1 成分だけ使う Let・引数を読まない光のループ・同じエントリの 2 つのループ・文のある枝の Select・エントリに書いた引数の順）を
  `pub def generateFlixCases(hooks: CpuHooks): String`
- 式 e を GLSL の関数 `vec3 name(…)` に生成した字。画素ごとの入力（点・法線・lightmap の色・かすみの前の色・空の向き・albedo・拡散の光・metallic と roughness）は
  `pub def toGlsl(name: String, perPixel: List[Vec3Input], e: Vec3Expr): String`
- 式 e を WGSL の関数 `fn name(…) -> vec3f` に生成した字（toGlsl と同じ木・同じ引数の並び）。場面の値は `r3d` の欄（Render3dWgsl の struct）で読み、
  `pub def toWgsl(name: String, perPixel: List[Vec3Input], e: Vec3Expr): String`
- WebGPU 描画用。pom の時だけ r3d_pom の x で選んだ点光源に y の遮蔽率を掛ける。
  `pub def toWgslFor(name: String, perPixel: List[Vec3Input], e: Vec3Expr, pom: Bool): String`

## LightModel3d.PointShadowCodegen — `engine/src/scene3d/LightModel3d/PointShadowCodegen.flix`
- GLSL の float r3d_pointShadowLit(int i, vec3 p, vec3 g, vec3 n)（uniform の宣言は ShaderAst が読んだ handle から出す）。
  `pub def toGlsl(): String`
- WGSL の fn r3d_pointShadowLit(i, p, g, n) -> f32（場面の値は r3d と r3dLight の欄。面の行は読む時だけ一辺 − 1 − 行 に返す）。
  `pub def toWgsl(): String`
- CPU の描き手の pointShadowLitAt の def の字（生成するファイルの mod の中に置く）。countLit = 面の地図・一辺・左下の画素 (x, y)・幅・比べる値・0・0 → 数 の関数の名前。
  `pub def toFlix(countLit: String): String`

## LightVolume3d — `engine/src/scene3d/LightVolume3d.flix`
- right と up は開口の中心を通る直交軸。外向きは right × up。towardLight は光源を向く方向。
  `pub type alias Settings = {right = Vec3.Vec3, up = Vec3.Vec3, towardLight = Vec3.Vec3, width = Float64, height = Float64, depth = Float64, range = Float64, mask = String, tint = Color, steps = Int32}`
- eye は視点、center は開口の中心。density は単位長さあたりの散乱係数。
  `pub type alias Frame = {eye = Vec3.Vec3, center = Vec3.Vec3, density = Float64}`
- ロード時に一度組み、返した関数へ毎フレーム視点と開口の位置を渡す。near は 0.1 未満を想定。
  `pub def projector(s: Settings): Frame -> Scene3d.Instance3d`
- 開口の横方向を最大8区間に分ける。境界はマスク上の U（0〜1、昇順）。
  `pub def projectorWithBands(s: Settings, boundaries: Vector[Float64]): (Frame, Vector[Float64]) -> Scene3d.Instance3d`

## LoadProgress — `engine/src/platform/LoadProgress.flix`
- 起動の読み込みの進み具合（区切りごとに 1 回）と、読み込みの仕事を回す口。
  `pub eff LoadProgress`
- phase = 今やっていること（起動画面の字）・done / total = その中の何本目 / 全何本（total 0 以下は本数不明）。
  `pub eff LoadProgress { def report(phase: String, done: Int32, total: Int32): Unit }`
- tasks を全部回してから戻る（並列にするかは handler が決める・ゲームは parMapWithProgress から使う）。
  `pub eff LoadProgress { def runTasks(phase: String, tasks: List[Unit -> Unit \ IO]): Unit }`
- PNG / JPEG を画素に戻すデコーダー。読み込みの関数の頭（本体のスレッド）で受け取り、並列の仕事へ引数で渡す
  `pub eff LoadProgress { def imageDecoder(): ImageData.ImageDecoder }`
- 後回しの素材（project.json の web.deferred）の取り具合を引く関数の組。読み込みの頭で受け取り、ループの中で使う。
  `pub eff LoadProgress { def downloads(): LoadProgress.AssetDownloads }`
- 読み込みの状態（Bevy の LoadState）。Queued = 行列で待つ・Downloading = 取っている・Downloaded = 取れて解く順番待ち・
  `pub enum LoadState with Eq, ToString { case Queued case Downloading case Downloaded case Loaded case Failed(String) }`
- 1 コマに解いてよい量（Unity の backgroundLoadingPriority）。Paused = 解かない（文字送り中など画面が動いていて止まりが見える）・
  `pub enum DecodeBudget with Eq, ToString { case Paused case Idle(Float64) case Covered(Float64) }`
- 後回しの素材を引く関数の組（どれもループの中で呼べる）。
  `pub type alias AssetDownloads = { stateOf = String -> LoadState \ IO, missing = Unit -> Set[String] \ IO, request = List[String] -> Unit \ IO, release = List[String] -> Unit \ IO, setBudget = DecodeBudget -> Unit \ IO, spentMs = Unit -> Float64 \ IO, missingGen = Unit -> Int32 \ IO, policyOf = String -> MissingPolicy \ IO, getCodeLoadState = Unit -> LoadState \ IO, isSplashShowing = Unit -> Bool \ IO, setLoadWait = Option[LoadWait] -> Unit \ IO, preparsedOf = String -> Option[Preparsed] \ IO }`
- 機種がメインの外で解いた結果の入れ物（作るのは機種の handler だけ・ゲームは作らない）。
  `pub type alias Preparsed = PreparsedData`
- 届いていない素材を使おうとした時の扱い。Wait = 届くまで待つ・Placeholder = 描かずに（フォントは先頭のフォントで）進む・Skip = 鳴らさずに進む。
  `pub enum OnMissing with Eq, ToString { case Wait case Placeholder case Skip }`
- 名前 1 つの扱い。onMissing = None は種類の既定（絵は待つ・一発の音は鳴らさず進む・ループの音は待たずに届いたら鳴る。ブラウザ版はフォントに placeholder を渡す）・
  `pub type alias MissingPolicy = { onMissing = Option[OnMissing], group = Option[String] }`
- 表に載っていない名前の扱い（両方 None）。
  `pub def defaultPolicy(): MissingPolicy`
- 待っている物の種類。Code = 後から取る wasm・Assets = 後回しの素材。
  `pub enum LoadWaitReason with Eq, ToString { case Code case Assets }`
- App のループが待っている所。names = まだ届いていない名前（並びは字の順）・waited = 待ち始めてからの秒・
  `pub type alias LoadWait = { reason = LoadWaitReason, names = List[String], waited = Float64, progress = Float64, pressed = Bool }`
- 後回しの無い機種の組: stateOf と getCodeLoadState はいつも Loaded・missing はいつも空・missingGen と spentMs はいつも 0・
  `pub def localDownloads(): AssetDownloads`
- 知らせを捨て、仕事を順に回す handler（headless の描き出し・動画・テスト・flow の再生）。
  `pub def runNoop(f: Unit -> a \ ef): a \ (ef - LoadProgress) + IO`
- tasks を 1 つずつ回し、最初に (phase, 0, n)・1 つ終わるたびに (phase, 終わった数, n) を report へ渡す（空なら何も渡さない）。
  `pub def runTasksInOrder(report: (String, Int32, Int32) -> Unit \ ef, phase: String, tasks: List[Unit -> Unit \ IO]): Unit \ ef + IO`
- xs を f で 1 つずつ作り、作るたびに (phase, 作った数, 全部の数) を知らせる（最初に (phase, 0, n)）。
  `pub def mapWithProgress(phase: String, f: a -> b \ ef, xs: List[a]): List[b] \ ef + LoadProgress`
- xs を f で作る（handler が並列に回す・結果の並びは xs のまま）。知らせと例外の決まりは runTasks のとおり
  `pub def parMapWithProgress(phase: String, f: a -> b \ IO, xs: List[a]): List[b] \ IO + LoadProgress`

## LoadProgress.Conformance — `engine/src/platform/LoadProgress/Conformance.flix`
- 確かめる handler と、テストの側が用意する道具。
  `pub type alias Harness = { handle = (Unit -> List[Int32] \ IO + LoadProgress) -> (List[Int32], List[(String, Int32, Int32)]) \ IO, sleepMs = Int64 -> Unit \ IO, fail = String -> Unit \ IO, nowMs = Unit -> Int64 \ IO, newFlag = Unit -> Flag \ IO }`
- スレッドをまたいで立てて読むフラグ。
  `pub type alias Flag = { raise = Unit -> Unit \ IO, isRaised = Unit -> Bool \ IO }`
- 知らせの並びと結果の並び: 後ろほど早く終わる 5 つの仕事で、結果は xs の順・最初が (p, 0, 5)・最後が (p, 5, 5)・
  `pub def orderViolations(harness: Harness): List[String] \ IO`
- 50 ms ごとの知らせ: 300 ms 眠る 1 つの仕事の間に、done 0 の知らせが 3 回以上届く（並列で回す handler だけが守る）。
  `pub def pollingViolations(harness: Harness): List[String] \ IO`
- 例外で抜ける: 最初の仕事が 20 ms で投げ、残りは 3 秒眠る。同じ message の例外で、残りを待たずに（2 秒より前に）抜け、
  `pub def failureViolations(harness: Harness): List[String] \ IO`

## LoadProgress.Deferred — `engine/src/platform/LoadProgress/Deferred.flix`
- 機種が返す道の状態の字（"queued" / "downloading" / "parsing" / "downloaded" / "loaded" / "failed:理由"）を LoadState へ。知らない字は Failed。
  `pub def loadStateOfText(text: String): LoadProgress.LoadState`
- items を道ごとにまとめる。道の並びは最初に出た順・道の中は元の順。
  `pub def groupByPath(pathOf: a -> String, items: List[a]): List[(String, List[a])]`
- 届く前の音に言われた事。playing = 鳴らせと言われて止めろと言われていない・ほかは最後に言われた値（言われていなければ None）。
  `pub type alias PendingSound = { playing = Bool, looping = Option[Bool], volume = Option[Float64], pitch = Option[Float64] }`
- 届く前の音への呼び出し（GameEngine.Audio の op のうち、届いた時に当て直す物）。
  `pub enum SoundCall with Eq, ToString { case Play case Stop case SetVolume(Float64) case SetPitch(Float64) case SetLooping(Bool) }`
- 名前 name の音への呼び出しを覚えた表へ合わせる。Stop は忘れる（届いても鳴らさず、音量も当てない）。
  `pub def notePendingSound(name: String, call: SoundCall, pending: Map[String, PendingSound]): Map[String, PendingSound]`
- 届いた音を鳴らすか。declaredLooping = 宣言（project.json の looping）でループするか。
  `pub def playsOnArrival(sound: PendingSound, declaredLooping: Bool): Bool`

## Log — `engine/src/core/Log.flix`
- stderr へ 1 行。効果は `unsafe IO` で隠す
  `pub def warn(line: String): Unit`
- 既定値へ替えた事実を定型文で 1 行知らせる。
  `pub def fellBack(domain: String, subject: String, fallback: String, reason: String): Unit`
- stderr へ 1 行知らせてから value を返す。純粋な関数の中で知らせるときはこれ。
  `pub def warnThen(line: String, value: a): a`
- fellBack の定型文で 1 行知らせてから value を返す。純粋な関数の中で知らせるときはこれ。
  `pub def fellBackThen(domain: String, subject: String, fallback: String, reason: String, value: a): a`
- lines を 1 行ずつ知らせてから value を返す（空なら何も出さない）。
  `pub def warnAllThen(lines: List[String], value: a): a`
- fellBack の定型文の 1 行（出さない）。行を集めて warnAllThen へ渡すときに使う。
  `pub def fellBackLine(domain: String, subject: String, fallback: String, reason: String): String`

## Mat4 — `engine/src/scene3d/Mat4.flix`
- `pub type alias Mat4 = Mat4Data`
- `pub def identity(): Mat4`
- a × b（点には b を先に当て、次に a を当てる）。
  `pub def mul(a: Mat4, b: Mat4): Mat4`
- 点を写す（w = 1 で掛け、w での割り算はしない。射影の行列には applyPerspective）。
  `pub def apply(m: Mat4, p: Vec3.Vec3): Vec3.Vec3`
- 向きを写す（w = 0。平行移動を受けない）。法線には normalMatrix を掛けた物を使う。
  `pub def applyDir(m: Mat4, d: Vec3.Vec3): Vec3.Vec3`
- 点を w = 1 で掛け、出た w で割る（projectionMatrix × viewMatrix の後の NDC）。w が 0 以下（目の後ろ）は None。
  `pub def applyPerspective(m: Mat4, p: Vec3.Vec3): Option[Vec3.Vec3]`
- 法線を写す行列（左上 3×3 の逆行列の転置。平行移動は持たない）。
  `pub def normalMatrix(m: Mat4): Mat4`
- 行優先の 16 個（cells[row * 4 + col]）。見方を変えるだけで写さない（判定の熱い所が 1 点ずつ record を作らずに引くため）。
  `pub def asRows(m: Mat4): Vector[Float64]`
- GL の uniform（glUniformMatrix4fv の transpose = false）に渡す列優先の 16 個。
  `pub def toColumns(m: Mat4): Vector[Float64]`
- 列優先の 16 個から作る（toColumns の逆・glTF の MAT4 と同じ並び）。長さが 16 でなければ Err。
  `pub def ofColumns(v: Vector[Float64]): Result[String, Mat4]`
- 逆行列。行列式がほぼ 0（1e-12 未満）なら None。
  `pub def inverse(m: Mat4): Option[Mat4]`
- 平行移動・回転・拡縮から行列を作る。回転はラジアンで Z → X → Y の順（Transform3d と同じ）。
  `pub def trs(at: Vec3.Vec3, rotation: Vec3.Vec3, scale: Vec3.Vec3): Mat4`
- 平行移動。
  `pub def translate(v: Vec3.Vec3): Mat4`
- 軸ごとの倍率。
  `pub def scale(v: Vec3.Vec3): Mat4`
- 3 本の行で左上 3×3 を組む（平行移動なし）。目の座標の軸を並べる時に使う。
  `pub def ofLinearRows(row0: Vec3.Vec3, row1: Vec3.Vec3, row2: Vec3.Vec3): Mat4`
- GL の透視（右手系の目の座標 → clip。奥行きは near で −1・far で +1。w = −z）。
  `pub def perspective(lens: { xScale = Float64, yScale = Float64, near = Float64, far = Float64 }): Mat4`
- GL の正射影（右手系の目の座標 → clip。奥行きは near で −1・far で +1。w = 1）。箱は目の座標の left..right・bottom..top と、目の前の向きに測った near..far。
  `pub def orthographic(box: { left = Float64, right = Float64, bottom = Float64, top = Float64, near = Float64, far = Float64 }): Mat4`
- Y 軸まわり（ラジアン）。増えると +Z が +X へ回る（カメラの yaw と同じ向き）。
  `pub def rotateY(angle: Float64): Mat4`
- X 軸まわり（ラジアン）。増えると +Z が −Y へ倒れる（カメラの pitch と同じ「正で下を向く」）。
  `pub def rotateX(angle: Float64): Mat4`
- Z 軸まわり（ラジアン）。増えると +X が +Y へ回る。
  `pub def rotateZ(angle: Float64): Mat4`

## Mesh3d — `engine/src/scene3d/Mesh3d.flix`
- 多角形 1 つ: 頂点の列（3 つ以上・凸・外から見て時計回り）と色。
  `pub type alias Polygon = { points = List[Vec3.Vec3], color = Color }`
- 頂点ごとに 4 つのジョイントの番号（スキンの中の何番目か）と重み（頂点 i の値は [4i, 4i + 4)）。
  `pub type alias SkinWeights = { joints = Vector[Int32], weights = Vector[Float64] }`
- `pub type alias Mesh3d = Mesh3dData`
- 多角形の列から作る。各多角形は頂点 0 を要に扇に割り、巻き方は入力のまま保つ（外から見て時計回りが表）。
  `pub def fromPolygons(polys: List[Polygon]): Mesh3d`
- 頂点の並びから作る。positions・normals・colors は頂点ごとに 3 つ、indices は 3 つで三角 1 枚（表は外から見て時計回り）。
  `pub def fromArrays(arrays: { positions = Vector[Float64], normals = Vector[Float64], colors = Vector[Float64], indices = Vector[Int32], skin = Option[SkinWeights] }): Result[String, Mesh3d]`
- uv を付ける（頂点ごとに u・v の 2 つ）。タンジェントは三角形の辺と uv の差から求める（初めて読む時に 1 回・GL と CPU は同じ値を読む）。
  `pub def withUvs(uvs: Vector[Float64], m: Mesh3d): Result[String, Mesh3d]`
- 外で求めたタンジェント（頂点ごとに x・y・z・w の 4 つ。glTF の TANGENT）で置き換える。xyz は長さ 1 にそろえる。
  `pub def withTangents(tangents: Vector[Float64], m: Mesh3d): Result[String, Mesh3d]`
- uv つきの多角形（uvs は points と同じ数・同じ並び）。
  `pub type alias TexturedPolygon = { points = List[Vec3.Vec3], uvs = List[Vec2.Vec2], color = Color }`
- uv つきの多角形の列から作る（割り方と法線は fromPolygons と同じ・3 点未満の多角形は捨てる）。
  `pub def fromTexturedPolygons(polys: List[TexturedPolygon]): Result[String, Mesh3d]`
- 箱投影の uv（形の座標 × scale。置き場所を動かしても絵が付いて動く）。三角形ごとに、面の法線の一番大きい軸の面へ写す:
  `pub def withBoxUvs(scale: Float64, m: Mesh3d): Mesh3d`
- 2 本目の uv（lightmap を読む UV。頂点ごとに u・v の 2 つ・(0, 0) が絵の左上）を付ける。Unity の uv2・Godot の UV2・
  `pub def withUvs2(uvs: Vector[Float64], m: Mesh3d): Result[String, Mesh3d]`
- Wavefront OBJ と .mtl の字から作る。読むのは v・vt・f（v/vt/vn の形は 1 番目と 2 番目の番号・負の番号はその行までの頂点から数える）・
  `pub def fromObj(objText: String, mtlText: String): Result[String, Mesh3d]`
- 頂点の色に k を掛けた形（1 を超えてよい。材質は絵 × 頂点の色なので、2 で頂点の色の 0.5 が絵のままの明るさになる）。
  `pub def scaleColors(k: Float64, m: Mesh3d): Mesh3d`
- 中身の鍵（位置・色・番号の 64 bit の鍵の 16 進 16 字・ContentHash。uv つきは uv とタンジェントも）。同じ中身なら同じ字になる。
  `pub def contentHash(m: Mesh3d): String`
- 中身の SHA-256（16 進 64 字。contentHash と同じ並びを流す）。引き当てた後に頂点を比べる道の無い鍵（ディスクに残す鍵）に使う。初めて読む時に 1 回だけ求める。
  `pub def contentSha256(m: Mesh3d): String`
- a と b の頂点と番号が同じか（位置・法線・色・番号・骨の重み・uv とタンジェント・2 本目の uv・頂点ごとの tint。浮動小数はビットで比べる）。
  `pub def isSameContent(a: Mesh3d, b: Mesh3d): Bool`
- 中身の鍵を key から作った物に差し替えた形（中身はそのまま）。key は、同じ key なら同じ中身だと呼ぶ側が約束できる字
  `pub def withContentKey(key: String, m: Mesh3d): Mesh3d`
- 軸にそろった箱（AABB）の最小と最大の角。
  `pub type alias Bounds = { min = Vec3.Vec3, max = Vec3.Vec3 }`
- 頂点の最小と最大（形の座標）。頂点の無い形は 0。
  `pub def bounds(m: Mesh3d): Bounds`
- 点の列を囲む軸にそろった箱（点が無ければ原点の大きさ 0 の箱）。
  `pub def boundsOfPoints(points: List[Vec3.Vec3]): Bounds`
- 箱 b の 8 つの角。
  `pub def cornersOf(b: Bounds): List[Vec3.Vec3]`
- `pub def triangleCount(m: Mesh3d): Int32`
- `pub def vertexCount(m: Mesh3d): Int32`
- 頂点の位置（形の座標。頂点ごとに x・y・z の 3 つ）。
  `pub def positions(m: Mesh3d): Vector[Float64]`
- 頂点の法線（長さ 1。頂点ごとに 3 つ。面積 0 の面は 0）。
  `pub def normals(m: Mesh3d): Vector[Float64]`
- 頂点の色（頂点ごとに r・g・b の 3 つ）。
  `pub def colors(m: Mesh3d): Vector[Float64]`
- 形の座標・法線・今の RGB から頂点色を焼き込む。UV・スキン・形は保つ。
  `pub def mapVertexColors(fn: (Vec3.Vec3, Vec3.Vec3, Color) -> Color, m: Mesh3d): Mesh3d`
- 頂点ごとに 4 つのジョイントの番号（スキンの中の何番目か）。ジョイントの無い形は None。
  `pub def skinJoints(m: Mesh3d): Option[Vector[Int32]]`
- 頂点ごとに 4 つの重み（足して 1）。ジョイントの無い形は None。
  `pub def skinWeights(m: Mesh3d): Option[Vector[Float64]]`
- 使っているジョイントの番号の最大（重みが 0 の欄の番号も数える）。ジョイントの無い形は None。
  `pub def maxSkinJoint(m: Mesh3d): Option[Int32]`
- 三角形の頂点の番号（3 つで 1 枚・外から見て時計回り）。
  `pub def indices(m: Mesh3d): Vector[Int32]`
- 頂点の uv（頂点ごとに u・v の 2 つ。(0, 0) が絵の左上）。uv の無い形は None。
  `pub def uvs(m: Mesh3d): Option[Vector[Float64]]`
- 頂点の 2 本目の uv（lightmap を読む UV。頂点ごとに u・v の 2 つ）。無い形は None。
  `pub def uvs2(m: Mesh3d): Option[Vector[Float64]]`
- 頂点のタンジェント（頂点ごとに x・y・z・w の 4 つ。cross(法線, xyz) × w が絵の上を向く）。uv の無い形は None。
  `pub def tangents(m: Mesh3d): Option[Vector[Float64]]`

## Mesh3dShapes — `engine/src/scene3d/Mesh3dShapes.flix`
- 箱（size = x・y・z の長さ）。原点が中心で、x は ±size.x/2・y は ±size.y/2・z は ±size.z/2。
  `pub def box(size: Vec3.Vec3, color: Color): List[Mesh3d.Polygon]`
- 円柱（下の半径 radius・上の半径 radiusTop・高さ height・横の分割 segments で、3 より小さければ 3）。原点が中心で y は ±height/2。
  `pub def cylinder(radius: Float64, radiusTop: Float64, height: Float64, segments: Int32, color: Color): List[Mesh3d.Polygon]`
- 円錐（底の半径 radius・高さ height）。cylinder の radiusTop = 0。原点が中心で、先が +height/2・底が -height/2。
  `pub def cone(radius: Float64, height: Float64, segments: Int32, color: Color): List[Mesh3d.Polygon]`
- 床の板（上向き・y = 0・size.x が X の長さ・size.y が Z の長さ）。原点が中心。上からだけ見える（裏は描かれない）。
  `pub def plane(size: Vec2.Vec2, color: Color): List[Mesh3d.Polygon]`
- 多角形の列を行列 m で動かす（移動・回転・拡大縮小。塔 = 箱 + 錐のように、複数の形を 1 つの Mesh3d にまとめる時に使う）。
  `pub def transformed(m: Mat4.Mat4, polys: List[Mesh3d.Polygon]): List[Mesh3d.Polygon]`
- 閉じた凸多面体 1 個の全辺を面取りする。各面を中心へ縮める割合 amount は 0〜1 未満（例 0.05）。
  `pub def bevel(amount: Float64, faces: List[Mesh3d.Polygon]): List[Mesh3d.Polygon]`

## Mip — `engine/src/scene3d/Mip.flix`
- 段を作る時の、4 つのテクセルの色の平均の仕方。SrgbCurve = 8bit の値を sRGB の曲線の値と見て、線形の量へ戻して平均し、
  `pub enum Average with Eq, ToString { case SrgbCurve case Raw }`
- テクスチャ 1 枚ぶんの画素（ARGB・正立・行優先）。Tex ノードが CPU 側で標本する素材。
  `pub type alias TexData = { width = Int32, height = Int32, pixels = Vector[Int32] }`
- 絵 tex の段の列（段 0 = tex・1 × 1 まで）。次の段の辺は floor(n / 2)（1 未満にはしない）で、
  `pub def build(average: Average, tex: TexData): List[TexData]`
- tex の長い辺が maxSide 以下になるまで、Raw の段と同じ縮め方で半分にした絵（もう収まっていれば tex のまま）。
  `pub def shrinkTo(maxSide: Int32, tex: TexData): TexData`
- half の絵（width × height・halves = 1 画素 r, g, b, α の half の bit・行優先）の段の列 (幅, 高さ, half の bit)（段 0 = 元の絵・1 × 1 まで）。
  `pub def buildRgba16Float(width: Int32, height: Int32, halves: Vector[Int16]): List[(Int32, Int32, Vector[Int16])]`
- 絵を読む座標の、画面の右隣と下隣の画素との差（uv の単位）。
  `pub type alias Derivatives = { dudx = Float64, dvdx = Float64, dudy = Float64, dvdy = Float64 }`
- 読む段の番号（GL と CPU で同じ式）。差の各成分から floor(d + 0.5) を引き（REPEAT で座標が 1 跳ぶ継ぎ目の画素で
  `pub def lodOf(d: Derivatives, width: Int32, height: Int32, levels: Int32): Float64`

## Model3d — `engine/src/scene3d/Model3d.flix`
- primitive 1 つ。mesh = 形（uv を持つ primitive だけ uv つき。ノードの world の行列は焼き込んである）・
  `pub type alias ModelPart = { mesh = Mesh3d.Mesh3d, material = Option[Scene3d.Material3d], node = Option[Int32], gltfMaterial = Option[GltfMaterial] }`
- `pub type alias Model3d = { mesh = Mesh3d.Mesh3d, skin = Option[Skin3d.Skin3d], clips = Map[String, AnimationClip3d.AnimationClip3d], parts = List[ModelPart], textures = List[Texture3d.Texture3d], nodes = List[ModelNode] }`
- 形と全部の parts の頂点の色に k を掛けた物（Mesh3d.scaleColors。今の色に掛けるので 2 回呼ぶと k × k 倍・NaN・負・無限の k は 1 として知らせる）。
  `pub def scaleVertexColors(k: Float64, model: Model3d): Model3d`
- glTF のノード 1 つ。座標は engine の座標（左手系。Gltf の頭の X の反転を済ませた物）。
  `pub type alias ModelNode = { name = String, parent = Option[Int32], local = Mat4.Mat4, world = Mat4.Mat4, localBounds = Option[Mesh3d.Bounds], parts = List[Int32] }`
- glTF の材質の alphaMode。Opaque = 不透明・Mask = alphaCutoff で抜く・Blend = 半透明。
  `pub enum AlphaMode with Eq, ToString { case Opaque case Mask case Blend }`
- glTF の材質の情報（読むだけ。描き方を決めるのは part#material）。
  `pub type alias GltfMaterial = { name = String, alphaMode = AlphaMode, alphaCutoff = Float64, doubleSided = Bool, baseColorTexture = Option[String], normalTexture = Option[String], emissiveTexture = Option[String], emissive = { r = Float64, g = Float64, b = Float64 }, metallic = Float64, roughness = Float64, metallicRoughnessTexture = Option[String], occlusionTexture = Option[String], occlusionStrength = Float64 }`
- 名前が name のノード（同じ名前が複数あれば nodes の並びの前）。たくさん引く時は nodesByName を 1 回作って引く。
  `pub def findNode(name: String, model: Model3d): Option[ModelNode]`
- 名前の一覧の印（空の物のノード。"MK_tv" など）の位置を 1 回で引く。全部あれば 名前 → 位置（nodeOrigin）の Map、
  `pub def nodeOrigins(names: List[String], model: Model3d): Result[List[String], Map[String, Vec3.Vec3]]`
- 名前 → ノード（同じ名前が複数あれば nodes の並びの前）。
  `pub def nodesByName(model: Model3d): Map[String, ModelNode]`
- 名前が prefix で始まるノード（nodes の並びの順）。Blender の書き出しの名前の決まり（"COL_" など）で集める。
  `pub def nodesWithPrefix(prefix: String, model: Model3d): List[ModelNode]`
- ノード node から出た parts（node#parts の順）。1 回ごとに parts を並べ直すので、たくさんのノードに回す時は partsByNode を 1 回作って引く。
  `pub def partsOfNode(node: ModelNode, model: Model3d): List[ModelPart]`
- ノードの番号（nodes の何番目か）→ そのノードから出た parts（parts の並びの順）。
  `pub def partsByNode(model: Model3d): Map[Int32, List[ModelPart]]`
- parts を 1 つずつ置いた物（parts の並びの順）。world = 模型全体を置く行列・材質は part の物・名前は part を持つノードの名前
  `pub def partInstances(world: Mat4.Mat4, model: Model3d): List[Scene3d.Instance3d]`
- ノードの world の原点（world の行列の平行移動の列）。
  `pub def nodeOrigin(node: ModelNode): Vec3.Vec3`
- ノード node から出た parts の形（world をベイクした頂点）を、そのノードの局所の座標へ戻す行列（焼き込みに使った world の逆行列）。
  `pub def partLocalToNode(node: ModelNode, model: Model3d): Option[Mat4.Mat4]`
- glb の読み方（絵を解くデコーダーと、project.json の "gltf" の選択肢と、機種がメインの外で解いた結果の引き方）。作るのは loader() だけ。
  `pub type alias Loader = LoaderData`
- 読み込みの頭（ループが回る前）で 1 回作り、並列の仕事や BackgroundLoad の decode へ渡す。
  `pub def loader(): Loader \ LoadProgress + Fs.FileRead`
- 道 path の glb を読む（読み込みの頭でも、並列の仕事の中でも呼べる）。読めない・壊れている時は Err（道つき）。
  `pub def load(loader: Loader, path: String): Result[String, Model3d] \ Fs.FileRead + IO`
- 読んだバイトから作る（BackgroundLoad.Group の decode など。path は鍵を作るのと Err に付けるのに使う）。
  `pub def decode(loader: Loader, path: String, bytes: Vector[Int8]): Result[String, Model3d] \ IO`
- morphs は model#parts と同じ順番。各 Map はターゲット名から頂点の差分を引く。
  `pub type alias MorphModel = { model = Model3d, morphs = Vector[GltfMorph.Targets] }`
- スキン付きメッシュ 1 個の GLB を一度読み、モデルと名前付きモーフを返す。対応形式は GltfMorph.decode。
  `pub def loadWithMorphs(loader: Loader, path: String): Result[String, MorphModel] \ Fs.FileRead + IO`
- BackgroundLoad などで取得した GLB のバイトからモデルとモーフを作る。
  `pub def decodeWithMorphs(loader: Loader, path: String, bytes: Vector[Int8]): Result[String, MorphModel] \ IO`

## MultiMesh2d — `engine/src/render2d/MultiMesh2d.flix`
- 中身（engine_world と render_gl の描き手が読む。ゲームは fieldsOf を呼ばず、build・withRotations・withScales・withColors で作る）。
  `pub type alias MultiMesh2dFields = { texture = String, sourceRect = Option[Rect2.Rect2], xs = Vector[Float64], ys = Vector[Float64], rotations = Vector[Float64], scales = Vector[Float64], colors = Option[Vector[Float64]], positionBounds = Option[Rect2.Rect2], maxScale = Float64 }`
- `pub type alias MultiMesh2d = MultiMesh2dData`
- texture の sourceRect（None は絵の全体）を、xs・ys の位置に 1 匹ずつ置く。位置の境界もここで出す。
  `pub def build(texture: String, sourceRect: Option[Rect2.Rect2], xs: Vector[Float64], ys: Vector[Float64]): MultiMesh2d`
- 列 v の i 番目（列が短ければ fallback）。
  `pub def valueAt(v: Vector[Float64], i: Int32, fallback: Float64): Float64`
- 1 匹ずつの回転（1 周 = 1.0・時計回りが正）。短ければ足りない匹は 0。
  `pub def withRotations(turns: Vector[Float64], mm: MultiMesh2d): MultiMesh2d`
- 1 匹ずつの大きさ（縦横同じ・絵の切り出しに掛ける倍率）。短ければ足りない匹は 1.0。
  `pub def withScales(scales: Vector[Float64], mm: MultiMesh2d): MultiMesh2d`
- i 匹目の色を colorOf(i) にする（sRGB。絵に掛ける。Sprite の tint と同じ意味）。
  `pub def withColors(colorOf: Int32 -> Color, mm: MultiMesh2d): MultiMesh2d`
- 中身を読む（engine_world と render_gl の描き手が読む。ゲームは呼ばない）。
  `pub def fieldsOf(mm: MultiMesh2d): MultiMesh2dFields`

## MultiMesh3d — `engine/src/scene3d/MultiMesh3d.flix`
- 中身（描き手と engine_tools 専用。ゲームは build・withColors・withMaterial で作る）。
  `pub type alias MultiMeshFields = { mesh = Mesh3d.Mesh3d, transforms = Vector[Float64], colors = Option[Vector[Float64]], material = Option[Scene3d.Material3d], blendRequested = Bool, bounds = Option[Mesh3d.Bounds], simulation = Option[Simulation3d.Simulation3d[Simulation3d.Elements]], castShadows = Bool }`
- `pub type alias MultiMesh3d = MultiMeshData`
- 動きを表すスカラー式。F は定数、+ - * は演算子で書ける。入力は animated から受け取る。
  `pub enum Signal with Eq, Order { case Input(Slot), F(Float64) case Add(Signal, Signal), Sub(Signal, Signal), Mul(Signal, Signal) case Sin(Signal), Cos(Signal), Abs(Signal), Fract(Signal) case Min(Signal, Signal), Max(Signal, Signal), Mix(Signal, Signal, Signal) }`
- 位置・回転（ラジアンで Z → X → Y）・拡縮の式。それぞれ (x,y,z)。
  `pub type alias Motion = { position = (Signal, Signal, Signal), rotation = (Signal, Signal, Signal), scale = (Signal, Signal, Signal) }`
- 初期値またはフレームから、式で使う値を選ぶ。登録は初期化時だけ。
  `pub type alias Input[a: Type, r: Eff] = (a -> Float64) -> Signal \ r`
- 毎フレーム、ゲームの状態を渡して現在の群れを得る。
  `pub type alias Animation[f] = f -> MultiMesh3d`
- 影を落とさない群れを作る。初期値とフレームの値を選び、動きの種類ごとに式を返す。種類が 1 つなら () を使う。
  `pub def animated(rc: Region[r], setup: { mesh = Mesh3d.Mesh3d, count = Int32, seed = Int32 -> s, color = Int32 -> Color, material = Scene3d.Material3d }, describe: (Input[s, Read[r] + Write[r]], Input[f, Read[r] + Write[r]]) -> (k -> Motion) \ Read[r] + Write[r]): (k -> Animation[f]) \ Read[r] + Write[r]`
- mesh を n 体、i 体目を worldOf(i) の行列で置く（行列の下の行は読まない）。群れ全体の境界もここで出す。
  `pub def build(mesh: Mesh3d.Mesh3d, n: Int32, worldOf: Int32 -> Mat4.Mat4): MultiMesh3d`
- 独立した群れを組み、渡した順にまとめる。各関数を 1 回ずつ呼び、並列に組める。
  `pub def collect(groups: List[Unit -> List[MultiMesh3d]]): List[MultiMesh3d]`
- 複数の部品で個体の姿勢を共有する。poseOf は個体ごとに 1 回だけ評価する。
  `pub def buildParts(count: Int32, poseOf: Int32 -> a, assemble: ((Mesh3d.Mesh3d, (Int32, a) -> Mat4.Mat4) -> MultiMesh3d) -> List[MultiMesh3d]): List[MultiMesh3d]`
- 全体の行列だけを更新する。色・材質・影の設定は元の群れから引き継ぐ。
  `pub def withTransforms(worldOf: Int32 -> Mat4.Mat4, mm: MultiMesh3d): MultiMesh3d`
- [start, end) に入る体だけ worldOf に元の添字を渡す。範囲外は無視する。
  `pub def withTransformsIn(range: { start = Int32, end = Int32 }, worldOf: Int32 -> Mat4.Mat4, mm: MultiMesh3d): MultiMesh3d`
- i 体目の色を colorOf(i) にする（sRGB。頂点の色に掛ける。instances の withTint と同じ意味）。
  `pub def withColors(colorOf: Int32 -> Color, mm: MultiMesh3d): MultiMesh3d`
- 材質を付ける。半透明の材質は不透明として描く（中の 1 体ずつを奥から手前に並べられないため）。描き手は初めて描くコマに 1 回知らせる。
  `pub def withMaterial(m: Scene3d.Material3d, mm: MultiMesh3d): MultiMesh3d`
- 群れが影の地図（太陽・スポット・点光源）に描かれるかを決める（既定 真）。偽の群れは色の pass・奥行きには今どおり描く。
  `pub def withCastShadows(on: Bool, mm: MultiMesh3d): MultiMesh3d`
- 連続した行列を読む（CPU の描き出しと engine_tools 専用）。描画時は Backend.blocksOf を使う。
  `pub def fieldsOf(mm: MultiMesh3d): MultiMeshFields`
- 置く体の数。
  `pub def countOf(mm: MultiMesh3d): Int32`
- i 体目の色（colors が無いか足りなければ白・描き手と engine_tools 専用）。
  `pub def colorAt(colors: Option[Vector[Float64]], i: Int32): Color`
- 体を原点に置いた 1 体（描き手と engine_tools 専用。材質のプログラム・絵の名前・先に用意する物を 1 体で決める時に使う）。
  `pub def headOf(mm: MultiMesh3d): Scene3d.Instance3d`
- 材質が読む絵の名前（体は同じ材質なので headOf の 1 体で数える・描き手と engine_tools 専用）。
  `pub def textureNamesOf(mm: MultiMesh3d): List[String]`
- 1 体ずつの置いた物に作り直した並び（CPU の描き手と描き出しの鍵が使う。来た順）。全部の体を作るので、毎コマ呼ぶ道（GL・WebGPU の描き手）では使わない。
  `pub def toInstances(mm: MultiMesh3d): List[Scene3d.Instance3d]`

## MultiMesh3d.Backend — `engine/src/scene3d/MultiMesh3d/Backend.flix`
- 頂点シェーダーに組み込む動きの式。フレームごとの値は uniform で渡す。
  `pub def motionSource(wgsl: Bool, m: Scene3d.MaterialFields): Option[String]`
- 描き手が行列を連結せずに読むためのブロックと描画設定。
  `pub def blocksOf(mm: MultiMesh3d.MultiMesh3d): MultiMesh3d.Fields[Vector[MultiMesh3d.Block]]`
- 描画専用。カメラと影のどちらにも入らないブロックを外し、行列の配列は共有する。
  `pub def visibleBlocks(keep: Mesh3d.Bounds -> Bool, mm: MultiMesh3d.MultiMesh3d): Option[MultiMesh3d.MultiMesh3d]`

## Noise — `engine/src/core/Noise.flix`
- 格子点 (x, y) と seed から決まる 32 bit の hash（PCG）。同じ入力は PC でもブラウザでも同じ値。
  `pub def hash2(x: Int32, y: Int32, seed: Int32): Int32`
- hash2 を 0 以上 1 未満の値にしたもの（下 8 bit を捨てた 24 bit を 2^24 で割る）。画素ごとのばらつきの元。
  `pub def hash2Unit(x: Int32, y: Int32, seed: Int32): Float64`
- 値のノイズ（0..1）。整数の格子点に hash2Unit の値を置き、間を 3x²−2x³ のなめらかな重みでつなぐ。
  `pub def value(x: Float64, y: Float64, seed: Int32): Float64`
- value を octaves 枚（1 以上）重ねた noise（0..1）。1 枚ごとに座標を 2 倍・強さを半分にし、強さの合計で割って 0..1 に収める。
  `pub def fbm(x: Float64, y: Float64, octaves: Int32, seed: Int32): Float64`
- 周期つきの value（0..1）。格子の番号を period（横・縦の格子の数・1 未満は 1）で折り返して hash に渡すので、
  `pub def valueTile(x: Float64, y: Float64, period: {x = Int32, y = Int32}, seed: Int32): Float64`
- valueTile を octaves 枚（1 以上）重ねた周期つきの fbm（0..1）。fbm と同じく枚ごとに座標を 2 倍・強さを半分・seed を 1 ずつずらし、
  `pub def fbmTile(x: Float64, y: Float64, octaves: Int32, period: {x = Int32, y = Int32}, seed: Int32): Float64`
- セル状のノイズ（0..1）。各セルに 1 つ置いた点のうち、一番近い点までの距離（1 を超えたら 1）。点の上で 0・セルの境で大きい。
  `pub def worley(x: Float64, y: Float64, seed: Int32): Float64`
- buildField で作る場の種類。それぞれ、同じ名前の 1 点版（value・fbm・worley・valueTile・fbmTile）と同じ値を返す。
  `pub enum FieldKind { case Value case Fbm(Int32) case Worley case ValueTile({x = Int32, y = Int32}) case FbmTile(Int32, {x = Int32, y = Int32}) }`
- 座標 (xs[i], ys[j]) の値を、種類に対応する 1 点版（Noise.value・fbm・worley・valueTile・fbmTile）に同じ座標と seed を渡した値と 1 ビットも違わずに並べた配列（行優先・添字 j * width + i）。
  `pub def buildField[r: Region](rc: Region[r], kind: FieldKind, xs: Array[Float64, r], ys: Array[Float64, r], seed: Int32): Array[Float64, r] \ Read[r] + Write[r]`

## Num — `engine/src/core/Num.flix`
- 0 以上 1 以下に収める。濃さ・進み具合・混ぜ具合など「0〜1 のはずの値」を
  `pub def clamp01(x: Float64): Float64`
- 中心 0 → 縁 1 の距離 t を濃さ 0..1 へ写す減衰（x = 1−t を 0..1 に収めて x²(3−2x)）。
  `pub def smoothFalloff(t: Float64): Float64`
- lo 以上 hi 以下に収める。lo > hi のときは lo を返す（範囲が無いので下端に丸める）。
  `pub def clamp(lo: Float64, hi: Float64, x: Float64): Float64`
- 整数版の clamp。lo > hi のときは lo を返す（clamp と同じ）。
  `pub def clampInt(lo: Int32, hi: Int32, x: Int32): Int32`
- 小数部だけを残す（1.25 → 0.25）。負でも 0 以上 1 未満になる（-0.25 → 0.75）ので、
  `pub def fract(x: Float64): Float64`
- 0 以上 period 未満へ折り返す。画面の端から端へ回り込む物（流れる雲・スクロールする床・
  `pub def wrapTo(period: Float64, x: Float64): Float64`
- 角（ラジアン）を −π 以上 π 未満へ折り返す。
  `pub def wrapAngle(a: Float64): Float64`
- 角 a から b への近い側の回り（ラジアン。−π 以上 π 未満）。a + angleDelta(a, b) は b と同じ向き。
  `pub def angleDelta(a: Float64, b: Float64): Float64`
- a と b の間を t（0〜1）で混ぜる。範囲外の t は伸ばしたまま（外挿）— 収めたいなら
  `pub def lerp(a: Float64, b: Float64, t: Float64): Float64`
- 床へ丸めて Int32 に落とす（-1.5 → -2）。ゼロ向き切り捨てではない — 負の座標でも
  `pub def floorInt(x: Float64): Int32`
- 最も近い整数へ丸めて Int32 に落とす（0.5 は上へ）。負でも床基準（-1.5 → -1）。
  `pub def roundInt(x: Float64): Int32`
- 平方根。負の数は NaN（Java の Math.sqrt と同じ）。
  `pub def sqrt(x: Float64): Float64`
- sin（角はラジアン）。
  `pub def sin(x: Float64): Float64`
- cos（角はラジアン）。
  `pub def cos(x: Float64): Float64`
- 点 (x, y) の向きの角（ラジアン・−π〜π）。引数は y が先（Java の Math.atan2 と同じ）。
  `pub def atan2(y: Float64, x: Float64): Float64`
- asin（答えはラジアン・−π/2〜π/2。−1〜1 の外は NaN）。
  `pub def asin(x: Float64): Float64`
- 自然対数。0 は −∞・負の数は NaN（Java の Math.log と同じ）。
  `pub def log(x: Float64): Float64`
- 1 周ぶんの角（2π）。円周に点を置く計算の共通の源。
  `pub def tau(): Float64`
- 円周率（値の源は tau — 2 で割るのは倍精度で正確）。
  `pub def pi(): Float64`

## PixelBuffer — `engine/src/core/PixelBuffer.flix`
- width × height の画素。範囲の外への書き込みは捨て、読むと 0 を返す（はみ出す線や円をそのまま描けるように）。
  `pub type alias PixelBuffer[r: Region] = { width = Int32, height = Int32, pixels = Array[Int32, r] }`
- 整数の座標。
  `pub type alias Point = { x = Int32, y = Int32 }`
- 左上 (x, y) から幅 width・高さ height の長方形。
  `pub type alias Rect = { x = Int32, y = Int32, width = Int32, height = Int32 }`
- 中心 center・半径 radius（画素の数）の円。
  `pub type alias Disk = { center = Point, radius = Int32 }`
- 全画素が 0（透明な黒）の w × h の描き先。w か h が 0 以下なら空。
  `pub def empty[r: Region](rc: Region[r], w: Int32, h: Int32): PixelBuffer[r] \ Write[r]`
- 画素 at を argb にする。範囲の外は何もしない。
  `pub def set[r: Region](at: Point, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r]`
- 画素 at の ARGB。範囲の外は 0。
  `pub def get[r: Region](at: Point, buffer: PixelBuffer[r]): Int32 \ Read[r]`
- rect を argb で塗る。範囲の外にはみ出した分は捨てる。
  `pub def fillRect[r: Region](rect: Rect, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r]`
- 中心からの距離が radius 以下の画素を argb で塗る（radius が 0 なら中心の 1 画素・負なら何もしない）。
  `pub def disk[r: Region](shape: Disk, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r]`
- startAt から endAt までの 1 画素幅の線を argb で引く（両端を含む・範囲の外の画素は捨てる）。
  `pub def line[r: Region](startAt: Point, endAt: Point, argb: Int32, buffer: PixelBuffer[r]): Unit \ Write[r]`
- いまの画素を ImageData に写す（以後 buffer を書き換えても出した絵は変わらない）。
  `pub def toImage[r: Region](buffer: PixelBuffer[r]): ImageData.ImageData \ Read[r]`

## Platform — `engine/src/platform/Platform.flix`
- キー・マウス・ゲームパッドの今の状態を読む。
  `pub eff Input`
- `pub eff Input { def isKeyPressed(key: GameEngine.Key): Bool }`
- `pub eff Input { def getMousePosition(): Vec2.Vec2 }`
- `pub eff Input { def isMouseButtonPressed(button: GameEngine.MouseButton): Bool }`
- 1 台目のゲームパッドのボタン・十字キー・スティックのどれかがいま押されて（倒されて）いるか。
  `pub eff Input { def isGamepadTouched(): Bool }`
- 1 台目のゲームパッドの機種（Xbox 配置の一般・Steam Input を通した物・つないでいない）。
  `pub eff Input { def gamepadKind(): GamepadMap.PadKind }`
- 1 台目のゲームパッドの左右のスティック。遊び（デッドゾーン）を外した値（GamepadMap.stickOf）で、長さ 0..1・右が +x・上が +y。
  `pub eff Input { def gamepadSticks(): { left = Vec2.Vec2, right = Vec2.Vec2 } }`
- 前回呼び出し以降に蓄積されたマウスホイールの y 方向 delta を返し、
  `pub eff Input { def consumeScrollDelta(): Float64 }`
- 前に呼んでからマウスが動いた量（design px・小数のまま。右と下が正）。キャプチャしている間（Window.setMouseCaptured(true)）も
  `pub eff Input { def consumeMouseDelta(): Vec2.Vec2 }`
- ウィンドウがキーとマウスの入力を受け取る状態（フォーカスがある）か。App が Frame#windowFocused に置く。
  `pub eff Input { def isWindowFocused(): Bool }`
- ウィンドウの状態と見た目（閉じるフラグ・大きさ・カーソル・全画面・タイトルの表示）。
  `pub eff Window`
- OS からのイベント（キー・マウス・ホイール・窓の大きさ・閉じるボタン）とゲームパッドの状態を取り込む。1 フレームに 1 回だけ呼ぶ
  `pub eff Window { def pollEvents(): Unit }`
- ウィンドウの閉じるフラグが立っているか（問うだけ。イベントは pollEvents が取り込む）。
  `pub eff Window { def shouldClose(): Bool }`
- ウィンドウの閉じるフラグを立てる・下ろす（GLFW の glfwSetWindowShouldClose）。false で閉じる要求を取り消す
  `pub eff Window { def setShouldClose(close: Bool): Unit }`
- design 座標の描き場の矩形。
  `pub eff Window { def getViewportRect(): Rect2.Rect2 }`
- 今の画面の情報（大きさ・画素の細かさ・最後の pointer の種類・端末の区分）。App が毎コマ読んで
  `pub eff Window { def getDisplay(): Display.Display }`
- マウスカーソル形状を切り替える。連続して同じ Cursor を渡しても問題ない（冪等）
  `pub eff Window { def setCursor(cursor: GameEngine.Cursor): Unit }`
- マウスカーソルの表示/非表示を切り替える。形状(setCursor)は「どんな絵か」、
  `pub eff Window { def setCursorVisible(visible: Bool): Unit }`
- マウスをウィンドウにキャプチャする（真）・放す（偽）。キャプチャしている間は矢印が消え、動きは Input.consumeMouseDelta だけに出る
  `pub eff Window { def setMouseCaptured(captured: Bool): Unit }`
- ウィンドウ⇄ボーダーレスフルスクリーンを切り替える。フルスクリーンはプライマリ
  `pub eff Window { def setFullscreen(on: Bool): Unit }`
- 直近の setFullscreen で今フルスクリーン中かを返す
  `pub eff Window { def isFullscreen(): Bool }`
- Draw2d.renderCommands で塗ったコマを画面へ出す（バッファの入れ替え）。1 フレームの終わりに 1 回だけ呼ぶ。
  `pub eff Window { def presentFrame(): Unit }`
- デバッグモード中であることをウィンドウタイトルで示す。
  `pub eff Window { def setDebugBadge(enabled: Bool): Unit }`
- 直前に画面へ塗ったコマを width × height へ縮小して path へ PNG 保存する。非対応バックエンドは false。
  `pub eff Window { def saveThumbnail(path: String, width: Int32, height: Int32): Bool }`
- 1 コマの経過時間。WhyNot Time と呼ばない: engine_world の Clock.Time と重なる。
  `pub eff FrameClock`
- 前フレームからの経過時間。EngineConfig#maxDeltaTime で上限クランプ済み。
  `pub eff FrameClock { def getDeltaTime(): Duration.Duration }`
- 現在の時刻（UTC エポックミリ秒。ヘッドレス・テスト・記録再生では 0）。
  `pub eff FrameClock { def wallTimeMillis(): Int64 }`
- 2D の描き物の列を出す口。
  `pub eff Draw2d`
- zIndex 混合で sprites・tileMaps・polygons を 1 フレーム描画する（積んだ面と 3D の場面も z の位置で合流させる）。
  `pub eff Draw2d { def renderCommands(sprites: List[GameEngine.Drawable], tileMaps: List[GameEngine.TileMapRenderCmd], polygons: List[GameEngine.PolygonRenderCmd], staticLayers: List[GameEngine.StaticLayerCmd]): Unit }`
- 宣言シェーダーの面 1 枚を、次の renderCommands の列へ積む。
  `pub eff Draw2d { def drawSurface(cmd: DrawCmd.SurfaceRenderCmd): Unit }`
- MultiMesh2d の群れ 1 つを、次の renderCommands の列へ積む（drawSurface と同じ「次の列へ積む」。描くのは renderCommands）。
  `pub eff Draw2d { def drawMultiMesh2d(cmd: DrawCmd.MultiMesh2dRenderCmd): Unit }`
- 次の画面への renderCommands で、design の外の余り（レターボックス・ピラーボックス）を、texture（Pass の名前。design の大きさに描いた絵）を
  `pub eff Draw2d { def fillLetterbox(texture: String): Unit }`
- 3D の場面を出す口。
  `pub eff Draw3d`
- 3D の場面 1 つを、次の Draw2d.renderCommands の列へ積む（深度で前後を決め、2D の並びの中では cmd#scene#zIndex の 1 点に入る）。
  `pub eff Draw3d { def drawScene3d(cmd: Scene3d.RenderCmd): Unit }`
- 遊びの途中で初めて出る物を GPU へ先に上げる。前と同じ cmd#key なら形と絵と材質は上げ直さず、集まり（cmd#groups）の作りかけだけを
  `pub eff Draw3d { def preload3d(cmd: Scene3d.PreloadCmd): Scene3d.PreloadProgress }`
- preload3d の、集まりを作る予算の締めを今から budgetMs ミリ秒後に開け直してから進める版（コマの世代は進めない）。
  `pub eff Draw3d { def preload3dWithin(cmd: Scene3d.PreloadCmd, budgetMs: Int32): Scene3d.PreloadProgress }`
- 描くのと重ねて進める仕事を 1 つずつ預ける口。
  `pub eff Tasks`
- `pub eff Tasks { def startTask(task: Unit -> JObject \ IO): Unit }`
- `pub eff Tasks { def finishTask(): JObject }`
- 仕事を重ねない handler（ブラウザ版・窓の無い描き手）: 預けた仕事を finishTask の時にその場で走らせる。
  `pub def runTasksInPlace(f: Unit -> a \ ef): a \ (ef - Tasks) + IO`
- 3D を描かない handler の組（テストの偽物）が張る、3D の場面を捨てる handler。
  `pub def runNoopDraw3d(f: Unit -> a \ ef): a \ ef - Draw3d`
- GPU に置く資源（タイルのバッファ・テクスチャ・字・シェーダーのプログラム）を用意し、寸法を引く。
  `pub eff GpuResources`
- タイルインスタンスデータを GPU VBO にアップロードし (vaoハンドル, count) を返す
  `pub eff GpuResources { def initTileBuffer(instances: List[GameEngine.TileInstance]): (GpuHandle.TileVao, Int32) }`
- 既存のタイル VAO のインスタンス VBO へ中身を入れ直す（VAO は増やさない）。
  `pub eff GpuResources { def updateTileBuffer(vaoId: GpuHandle.TileVao, instances: List[GameEngine.TileInstance]): (GpuHandle.TileVao, Int32) }`
- 実行時に生成した画素を、名前付きテクスチャとして使えるようにする。
  `pub eff GpuResources { def ensureTexture(name: String, key: String, width: Int32, height: Int32, argb: Vector[Int32]): Unit }`
- ensureTexture で上げた絵を GPU から捨て、同じ名前と key で上げ直せる状態に戻す。
  `pub eff GpuResources { def dropTexture(name: String): Unit }`
- アトラスにまだ無い字を、いま生成してアトラスに足す。
  `pub eff GpuResources { def ensureGlyphs(textureName: String, codepoints: Set[Int32]): Unit }`
- `pub eff GpuResources { def getFontAtlas(name: String): FontAtlas }`
- 指定したテクスチャ名の元画像サイズ等を取得する。
  `pub eff GpuResources { def getTextureInfo(name: String): Option[GameEngine.TextureInfo] }`
- Spec を GLSL プログラムへコンパイルしハンドルを返す（起動時/リロード時に 1 回）。
  `pub eff GpuResources { def buildProgram(spec: ShaderDoc.Spec): GpuHandle.ShaderProgram }`
- 1 コマごとの、描く側の診断（FrameDiagnostics）。
  `pub eff Diagnostics`
- 集めるかを切り替える。切っている間は数えない。入れるのは DEBUG の起動だけ（本番で数える負担を作らない）。
  `pub eff Diagnostics { def setDiagnosticsEnabled(on: Bool): Unit }`
- 前に取り出してから溜まった診断を返し、空に戻す（Input.consumeScrollDelta と同じ取り出し方）。
  `pub eff Diagnostics { def consumeDiagnostics(): FrameDiagnostics.Diagnostics }`
- F8 の注釈を書き出す開発の道具。WhyNot Services に入れない: 開発の道具の入口へ寄せて、持たない handler の組
  `pub eff Annotation`
- 注釈一式（screenshot.png / highlighted.png / annotation.json / README.md）を
  `pub eff Annotation { def saveAnnotation(req: GameEngine.AnnotationRequest): Option[String] }`
- 描く effect の束（同じ handler の組から張る 3 つ。上の「積む op と出す op」）。
  `pub type alias Rendering = Draw2d + Draw3d + GpuResources`
- App.launch が要る機種の effect の束。
  `pub type alias Services = Input + Window + FrameClock + Rendering + RenderTarget.Target + GameEngine.Audio + Diagnostics + Tasks`

## Polygon — `engine/src/render2d/Polygon.flix`
- 任意の頂点列から Polygon を生成する（alpha=1.0 不透明）。
  `pub def make(points: List[Vec2.Vec2], color: Color): Polygon`
- 半径 `radius`（px）の円を 12 角形として生成する。小さなマーカーには十分滑らか。
  `pub def circle(radius: Float64, color: Color): Polygon`
- 単位円上の 12 点（30°刻み）。engine に三角関数 FFI を持ち込まないための定数テーブル。
  `pub def unitCircle12(): List[Vec2.Vec2]`
- 埋め込んだ Transform 部品を取り出す
  `pub def transform(poly: Polygon): Transform`
- Transform 部品に関数を適用して差し替える
  `pub def mapTransform(f: Transform -> Transform \ ef, poly: Polygon): Polygon \ ef`
- 埋め込んだ Visual 部品を取り出す
  `pub def visual(poly: Polygon): Visual`
- Visual 部品に関数を適用して差し替える
  `pub def mapVisual(f: Visual -> Visual \ ef, poly: Polygon): Polygon \ ef`
- `pub def setAlpha(alpha: Float64, poly: Polygon): Polygon`
- スクリーン px の塗り潰しコマンドに変換する。`screenPos` は描画原点
  `pub def toRenderCmd(screenPos: Vec2.Vec2, scaleVec: Vec2.Vec2, poly: Polygon): GameEngine.PolygonRenderCmd`

## PortableMath — `engine/src/core/PortableMath.flix`
- 平方根（IEEE で正しく丸めるので JVM と wasm で同じ）。
  `pub def sqrt(x: Float64): Float64`
- sin。[-π, π) へ畳んでから四分円で [-π/4, π/4] の多項式へ寄せる。-360〜360 度で Math.sin との差は 1e-12 未満。
  `pub def sin(x: Float64): Float64`
- cos（sin を π/2 ずらす）。
  `pub def cos(x: Float64): Float64`
- atan2(y, x)。返す角は [-π, π]。(0, 0) は 0。y が -0.0 で x が負の時も π を返す（Math.atan2 は -π）。
  `pub def atan2(y: Float64, x: Float64): Float64`

## Pose3d — `engine/src/scene3d/Pose3d.flix`
- `pub type alias Pose3d = PoseData`
- 局所の姿勢（AnimationClip3d.sample か blend の結果）を親から順に重ねる。
  `pub def compute(skin: Skin3d.Skin3d, local: Vector[Skin3d.JointPose]): Pose3d`
- `pub def jointCount(p: Pose3d): Int32`
- 2 つの局所の姿勢を混ぜる（t = 0 で a・1 で b）。平行移動と倍率は 2 つの値の間をなめらかにつなぎ、回転は球面の上で。
  `pub def blend(a: Vector[Skin3d.JointPose], b: Vector[Skin3d.JointPose], t: Float64): Vector[Skin3d.JointPose]`
- 姿勢の鍵: joint 行列の並びの全部の数のビットから作る 64 bit（初めて読んだ時に求める）。同じ並びは必ず同じ鍵になり、
  `pub def keyOf(p: Pose3d): Int64`
- ジョイントの番号の順の joint 行列（GL の joint texture・CPU のスキニングが読む）。
  `pub def jointMatrices(p: Pose3d): Vector[Mat4.Mat4]`
- ジョイントの変換（rootTransform × world。形の座標で、インスタンスの world 行列はまだ掛かっていない）。
  `pub def jointTransform(p: Pose3d, joint: Int32): Mat4.Mat4`

## PostProcess — `engine/src/shader/PostProcess.flix`
- トーンマップの曲線（Unity の Tonemapping Mode・Unreal の Filmic と同じ役目）。
  `pub enum Tonemap with Eq, ToString { case AcesFitted case Reinhard }`
- 既定の露出（stop の数。2^stops 倍してから曲線に掛ける）。PostStack の既定は 0（withExposure）。曲線の正規化で落ちる白を持ち上げる値で、
  `pub def defaultExposure(): Float64`
- 既定の白の点（この明るさで 1 になる）。
  `pub def defaultWhitePoint(): Float64`
- ITU-R BT.709 の明るさ（0.2126 r + 0.7152 g + 0.0722 b）。
  `pub def luma709(r: Field, g: Field, b: Field): Field`
- spec の色を、露出 2^exposureStops を掛けてから op でトーンマップした色にした Spec（α はそのまま）。
  `pub def tonemapped(op: Tonemap, exposureStops: Float64, whitePoint: Float64, spec: ShaderDoc.Spec): ShaderDoc.Spec`
- tonemapped の、トーンマップの後の色に after を掛ける形（色調・かすみなど 0..1 を前提にした仕上げを同じ面の中で）。
  `pub def tonemappedWith(op: Tonemap, exposureStops: Float64, whitePoint: Float64, after: (Field, Field, Field) -> Shade, spec: ShaderDoc.Spec): ShaderDoc.Spec`
- 曲線を whitePoint で 1 になるようにそろえ、0..1 に切った場（x は露出を掛けて 0 で下切りした値）。whitePoint が 0 以下ならそろえない。
  `pub def tonemapCurve(op: Tonemap, whitePoint: Float64, x: Field): Field`
- source の Pass を FXAA 3.11（PC の簡単な版）でならした面。斜めの 4 点（NW・NE・SW・SE）と真ん中の明るさから縁の向きを出し、
  `pub def fxaaSpec(source: String): ShaderDoc.Spec`

## ProcessEnv — `engine/src/platform/ProcessEnv.flix`
- 今のプロセスの環境変数を丸ごと表にする。
  `pub def snapshot(): Map[String, String] \ IO`
- 0 ならそのまま戻り、それ以外はその終了コードでプロセスを終える。
  `pub def exitWith(code: Int32): Unit \ IO`

## ProjectLoader — `engine/src/core/ProjectLoader.flix`
- project.json から組み立てた、engine 起動に渡すための設定。
  `pub type alias ProjectConfig = { rootDir = String, glyphs = String, designWidth = Int32, designHeight = Int32, windowWidth = Int32, windowHeight = Int32, title = String, textureManifest = List[{name = String, path = String, hasAlpha = Bool}], fontManifest = List[{name = String, path = String, fontSize = Float64, effectRange = Option[Float64], antialias = Bool}], soundManifest = List[{name = String, path = String, looping = Bool}], clearColor = Color, maxDeltaTime = Float64, scene3dTextureBudgetMB = Int32, scene3dTextureBudgetCount = Int32 }`
- 読み込み結果。シーンは別途 `findSceneFiles` で列挙する。
  `pub type alias Project = { rootDir = String, config = ProjectConfig, portraitDesign = Option[PortraitDesign], landscapeDesign = Option[LandscapeDesign], gltf = Gltf.LoadOptions }`
- `pub type alias PortraitDesign = { width = Int32, minHeight = Int32, maxHeight = Int32 }`
- スマホ横持ち時のワイド design の決め方（project.json の web.landscapeDesign）。
  `pub type alias LandscapeDesign = { height = Int32, minWidth = Int32, maxWidth = Int32 }`
- 横のワイド design の大きさ（幅, 高さ）。view = 描き先の大きさ（CSS px など。比だけを使う）。
  `pub def landscapeDesignOf(spec: LandscapeDesign, view: Vec2.Vec2): (Int32, Int32)`
- 縦の design の大きさ（幅, 高さ）。view = 描き先の大きさ（CSS px など。比だけを使う）。view が 0 以下なら高さは minHeight。
  `pub def portraitDesignOf(spec: PortraitDesign, view: Vec2.Vec2): (Int32, Int32)`
- 縦で起動する時の設定: design を portraitDesignOf に替え、窓の大きさを view にした config。縦の指定が無ければ None（横のまま起動する）。
  `pub def portraitConfigOf(proj: Project, view: Vec2.Vec2): Option[ProjectConfig]`
- project.json を読んで Project を組み立てる。
  `pub def loadProject(rootDir: String): Result[String, Project] \ {Fs.FileRead}`
- flix.toml の依存の行 `"github:ababup1192/flix_game_engine" = { version = "x.y.z", … }` の版。
  `pub def engineVersionOf(toml: String): Option[String]`

## Projection — `engine/src/render2d/drawable/Projection.flix`
- ビュー変換: screenPos = worldPos * scale - offset。
  `pub type alias ViewTransform = { offset = Vec2.Vec2, scale = Vec2.Vec2 }`
- カメラ位置 `center` を画面中央に置く投影を作る。
  `pub def viewTransform(zoom: Vec2.Vec2, center: Vec2.Vec2, viewport: {viewportWidth = Float64, viewportHeight = Float64}): ViewTransform`

## Quat — `engine/src/scene3d/Quat.flix`
- `pub type alias Quat = { x = Float64, y = Float64, z = Float64, w = Float64 }`
- 回さない向き。
  `pub def identity(): Quat`
- 軸 axis（長さは問わない）のまわりに radians 回る向き。軸が長さ 0（や NaN）なら identity。
  `pub def fromAxisAngle(axis: Vec3.Vec3, radians: Float64): Quat`
- 長さ 1 に直した物。長さ 0 の時は identity。
  `pub def normalized(q: Quat): Quat`
- b で回してから a で回す回転（Mat4.mul と同じ並び。Rot2.mul とは逆）。
  `pub def mul(a: Quat, b: Quat): Quat`
- 逆の回転。q は長さ 1 として読む。
  `pub def inverse(q: Quat): Quat`
- ベクトル v を q で回す。q は長さ 1 として読む。
  `pub def rotate(q: Quat, v: Vec3.Vec3): Vec3.Vec3`
- 向き a を向き b へ最短で回す回転（長さは問わない）。どちらかが長さ 0 なら identity。
  `pub def rotationArc(a: Vec3.Vec3, b: Vec3.Vec3): Quat`
- a から b へ球面の上をなめらかにつなぐ（t = 0 で a・1 で b。結果は長さ 1）。
  `pub def slerp(a: Quat, b: Quat, t: Float64): Quat`
- 回転の行列（平行移動なし）。q は長さ 1 として読む。
  `pub def toMat4(q: Quat): Mat4.Mat4`

## RadialBuiltin — `engine/src/render2d/RadialBuiltin.flix`
- テクスチャの 1 辺の px 数（正方形）。Render.lightAt / darkAt が
  `pub def size(): Int32`
- 明かり（Add 用）のテクスチャ名。`__` で始めるのはゲームのアセット名と
  `pub def lightName(): String`
- 翳り（Multiply 用）のテクスチャ名。
  `pub def darkName(): String`
- 明かりの画素列（ARGB・行優先）。中心が白・外へ滑らかに減衰。
  `pub def lightPixels(): Vector[Int32]`
- 翳りの画素列（ARGB・行優先）。中心が黒・縁で白、alpha は常に不透明。
  `pub def darkPixels(): Vector[Int32]`

## Ray3d — `engine/src/scene3d/Ray3d.flix`
- `pub type alias Ray3d = RayData`
- 当たった所。distance = 始まりからの距離（m）・point = 当たった点・normal = 当たった面の向き（長さ 1・レイの来た側を向く）。
  `pub type alias RayHit = { distance = Float64, point = Vec3.Vec3, normal = Vec3.Vec3 }`
- pickNearest の的。Shape = 当たり判定の形・Mesh = 形と、形の座標 → world の行列（三角形を全部見る）。
  `pub enum RayTarget { case Shape(CollisionShape3d) case Mesh(Mesh3d.Mesh3d, Mat4.Mat4) }`
- origin から toward の向きへ伸びるレイ。toward の長さが 0 か NaN・無限大を含む時は、何にも当たらないレイ。
  `pub def ray3d(origin: Vec3.Vec3, toward: Vec3.Vec3): Ray3d`
- 始まりの点。
  `pub def origin(r: Ray3d): Vec3.Vec3`
- 向き（長さ 1。何にも当たらないレイは 0）。
  `pub def direction(r: Ray3d): Vec3.Vec3`
- 始まりから distance だけ進んだ点。
  `pub def pointAt(r: Ray3d, distance: Float64): Vec3.Vec3`
- 箱 b に外から当たる所（maxDistance まで）。始まりが箱の中（面の上を含まない）なら None（Unity の Raycast・Godot の intersect_ray と同じ）。
  `pub def hitBox(r: Ray3d, maxDistance: Float64, b: CollisionShape3d.Box3d): Option[RayHit]`
- 球 s に外から当たる所（maxDistance まで）。始まりが球の中（面の上を含まない）・半径が 0 以下なら None。
  `pub def hitSphere(r: Ray3d, maxDistance: Float64, s: CollisionShape3d.Sphere3d): Option[RayHit]`
- 縦のカプセル c に外から当たる所（maxDistance まで）。始まりがカプセルの中（面の上を含まない）・半径が 0 以下なら None。
  `pub def hitCapsule(r: Ray3d, maxDistance: Float64, c: CollisionShape3d.Capsule3d): Option[RayHit]`
- 三角形 (a, b, c) に当たる所（表裏とも・縁を含む・maxDistance まで）。面積 0 の三角形とレイが面に平行な時は None。
  `pub def hitTriangle(r: Ray3d, maxDistance: Float64, a: Vec3.Vec3, b: Vec3.Vec3, c: Vec3.Vec3): Option[RayHit]`
- 無限の平面（point を通り、向き normal）に当たる所（表裏とも・maxDistance まで。Unity の Plane.Raycast・Godot の Plane.intersects_ray と同じ）。
  `pub def hitPlane(r: Ray3d, maxDistance: Float64, point: Vec3.Vec3, normal: Vec3.Vec3): Option[RayHit]`
- 形 mesh（形の座標）を world で置いた物に当たる所（三角形の表裏とも）。境界の箱に触れない時は三角形を見ない。
  `pub def hitMesh(r: Ray3d, maxDistance: Float64, mesh: Mesh3d.Mesh3d, world: Mat4.Mat4): Option[RayHit]`
- 置いた物の列のうち、レイが一番近くで当たる物とその所（当たらなければ None。同じ距離なら列の前）。
  `pub def nearestInstance(r: Ray3d, maxDistance: Float64, instances: List[Scene3d.Instance3d]): Option[(Scene3d.Instance3d, RayHit)]`
- 置いた物 i に当たる所。骨つきの物（Scene3d.skinningOf が Some）は形の境界の箱だけで見る
  `pub def hitInstance(r: Ray3d, maxDistance: Float64, i: Scene3d.Instance3d): Option[RayHit]`
- 形 1 つに当たる所。
  `pub def hitShape(r: Ray3d, maxDistance: Float64, shape: CollisionShape3d): Option[RayHit]`
- 的の列のうち、レイが最初に当たる物と当たった所（maxDistance まで。同じ距離なら並びの前）。
  `pub def pickNearest(r: Ray3d, maxDistance: Float64, targets: List[(a, RayTarget)]): Option[(a, RayHit)]`
- glTF のノードの列から、当たり判定の箱の的の列を作る（mesh の無いノードは飛ばす）。鍵は keyOf がノードから決める。
  `pub def boxTargetsOf(keyOf: Model3d.ModelNode -> a, nodes: List[Model3d.ModelNode]): List[(a, RayTarget)]`

## Rect — `engine/src/render2d/Rect.flix`
- デフォルト値で Rect を生成する（alpha は 1.0 = 不透明）
  `pub def make(size: Vec2.Vec2, color: Color): Rect`
- 埋め込んだ Transform 部品を取り出す
  `pub def transform(rect: Rect): Transform`
- Transform 部品に関数を適用して差し替える
  `pub def mapTransform(f: Transform -> Transform \ ef, rect: Rect): Rect \ ef`
- 埋め込んだ Visual 部品を取り出す
  `pub def visual(rect: Rect): Visual`
- Visual 部品に関数を適用して差し替える
  `pub def mapVisual(f: Visual -> Visual \ ef, rect: Rect): Rect \ ef`
- alpha を設定する
  `pub def setAlpha(alpha: Float64, rect: Rect): Rect`
- 角丸半径（px）を設定する。0 で矩形、>0 で角丸（BoxStyle 経由）。
  `pub def setCornerRadius(radius: Float64, rect: Rect): Rect`
- 枠線の色を設定する。
  `pub def setBorderColor(color: Color, rect: Rect): Rect`
- 枠線の不透明度を設定する（0 で枠なし）。
  `pub def setBorderAlpha(alpha: Float64, rect: Rect): Rect`
- 枠線の太さ（design px）を設定する。0 以下で枠なし。小数も可。
  `pub def setBorderWidth(width: Float64, rect: Rect): Rect`
- 枠線の太さ（design px）を取得する。
  `pub def getBorderWidth(rect: Rect): Float64`
- 45° 斜線ハッチを設定する。width<=0 または alpha<=0 で無効。
  `pub def setStripe(color: Color, alpha: Float64, width: Float64, period: Float64, rect: Rect): Rect`
- 表示サイズ（描画矩形の幅・高さ）を取得する
  `pub def getSize(rect: Rect): Vec2.Vec2`
- 表示サイズを設定する。リサイズ編集の主たる更新先で、`scale` ではなく
  `pub def setSize(size: Vec2.Vec2, rect: Rect): Rect`
- Drawable に変換する（texture="" でテクスチャなしを示す）
  `pub def toDrawable(rect: Rect, globalPos: Vec2.Vec2): GameEngine.Drawable`

## Rect2 — `engine/src/core/Rect2.flix`
- 矩形: position = 左上座標、size = 幅と高さ
  `pub type alias Rect2 = {position = Vec2.Vec2, size = Vec2.Vec2}`
- 原点 (0, 0) から指定サイズの矩形を作成する
  `pub def fromSize(size: Vec2.Vec2): Rect2`
- 矩形の終端（右下）座標を返す
  `pub def end(rect: Rect2): Vec2.Vec2`
- 矩形の面積を返す
  `pub def area(rect: Rect2): Float64`
- 矩形の中心座標を返す
  `pub def center(rect: Rect2): Vec2.Vec2`
- 指定した点が矩形に含まれるか判定する
  `pub def hasPoint(point: Vec2.Vec2, rect: Rect2): Bool`
- 2 つの矩形の交差（重なっている部分）。重なりが無ければ size が 0 以下の矩形を返す —
  `pub def intersect(a: Rect2, b: Rect2): Rect2`
- 全方向に amount 分だけ広げた矩形を返す。負の値なら縮む（内側の余白）。
  `pub def grow(amount: Float64, rect: Rect2): Rect2`

## RenderTarget — `engine/src/platform/RenderTarget.flix`
- ターゲットを開くたびに前の中身をどう始末するかの 3 択（wgpu / Vulkan の LoadOp と同じ語彙）。
  `pub enum LoadOp { case Keep case Clear(Color) case ClearTransparent }`
- ターゲットの寸法の基準。Design = design 解像度（ドット絵の画素の大きさにそろえる）・
  `pub enum Basis with Eq, ToString { case Design case Window }`
- ターゲットの画素の形式（wgpu の TextureFormat と同じ名前）。
  `pub enum Format with Eq, ToString { case Rgba8Unorm case Rgba16Float case R32Float }`
- ターゲットの作り方（毎コマの中身 = Render.Pass とは別に、名前ごとに 1 つ）。wgpu / Unity の
  `pub type alias Descriptor = { scale = Float64, basis = Basis, format = Format, samples = Int32 }`
- 既定（design 解像度そのまま・Rgba8Unorm・MSAA なし）。
  `pub def defaultDescriptor(): Descriptor`
- 描き先の画素そのまま（窓が 1920 × 1080 なら 1920 × 1080 で描く）・Rgba8Unorm・MSAA なし。
  `pub def windowDescriptor(): Descriptor`
- d の形式を Rgba16Float にした作り方（1 を超える明るさを持つ Pass。`RenderTarget.withHdr(RenderTarget.windowDescriptor())`）。
  `pub def withHdr(d: Descriptor): Descriptor`
- d の 1 画素の標本の数を samples にした作り方（MSAA: 3D の手すり・金網・電線のような細い物の欠けとちらつきを抑える。
  `pub def withMsaa(samples: Int32, d: Descriptor): Descriptor`
- 描く時の標本の数（1・2・4・8 のどれか。samples を超えない一番大きい物・1 未満は 1）。GPU の上限は描き手が掛ける。
  `pub def samplesOf(d: Descriptor): Int32`
- n を超えない 1・2・4・8 の一番大きい物（1 未満は 1）。
  `pub def samplesAtMost(n: Int32): Int32`
- scale が範囲（0 より大きく 1 以下・有限）の中か。外なら scaleOf が 1.0 に直す（Render.resolvePassReads が知らせる）。
  `pub def isScaleInRange(d: Descriptor): Bool`
- 範囲に収めた倍率。0 以下・1 より大きい・非有限は 1.0（既定値で続ける。知らせるのは呼び手）。
  `pub def scaleOf(d: Descriptor): Float64`
- ターゲットのテクセル寸法。どの経路もこの 1 本で決める（GL・描き出し・App が別々に丸めると 1px 割れる）。
  `pub def texelSizeOf(design: Vec2.Vec2, pixelScale: Float64, d: Descriptor): (Int32, Int32)`
- 自分の名前を読む Pass が、前のコマの中身（history）を読むための別名。Render.resolvePassReads が書き換え、
  `pub def historyName(name: String): String`
- ターゲットを開く時の宣言（Target.beginTarget に渡す 1 つ）。
  `pub type alias TargetSpec = { name = String, width = Int32, height = Int32, format = Format, clear = LoadOp, samples = Int32 }`
- レンダーターゲットへの描き込み先の切り替え。
  `pub eff Target`
- ターゲットを開く。以降の Platform.Draw2d.renderCommands は画面でなくここに描かれる（Platform.Window.presentFrame で画面へ出る物にもならない）。
  `pub eff Target { def beginTarget(spec: RenderTarget.TargetSpec): Unit }`
- 描き手の design px → 描き先の画素の倍率（窓なら窓の実際の大きさに収めた倍率・動画やスクリーンショットはその書き出しの倍率）。
  `pub eff Target { def pixelScale(): Float64 }`
- ターゲットを閉じて描画先を画面へ戻す。
  `pub eff Target { def endTarget(): Unit }`
- レンダーターゲットを使わないゲーム・GL の無い環境（テスト等）向けの何もしないハンドラ。
  `pub def runNoop(f: Unit -> a \ ef + Target): a \ ef`

## RenderUtil — `engine/src/core/RenderUtil.flix`
- Float64 → Float32 (GL uniform 用)
  `pub def f32(v: Float64): Float32`
- Float64 → Int32 (四捨五入)
  `pub def floatToInt32(v: Float64): Int32`

## RootMotion — `engine/src/scene3d/RootMotion.flix`
- 移動の差。side = 右（m）・forward = 前（m）は区間の始めに向いていた方から見た長さ。yaw = 向きの変化（ラジアン。heading と同じ回り）。
  `pub type alias Delta = { side = Float64, forward = Float64, yaw = Float64 }`
- 道のりの 1 点。クリップの始めの向きから見た位置（m）と向き。yaw は折り返さず続きの値。
  `pub type alias Key = { time = Float64, side = Float64, forward = Float64, yaw = Float64 }`
- `pub type alias RootMotion = MotionData`
- duration = 姿勢のクリップの長さ（AnimationClip3d.duration(clip)）。keys の time は 0 以上で増える順。最後の time が 0.001 秒以内で超える分は duration に丸める。
  `pub def make(spec: { duration = Float64, keys = Vector[Key] }): Result[String, RootMotion]`
- `pub def zero(): Delta`
- 時刻 t0 から t1 までの移動。loop が真なら、終わりをまたいだ分も何ループでも続けて数える（t1 は折り返さずに渡す）。偽なら範囲の外は端で止まる。
  `pub def between(m: RootMotion, t0: Float64, t1: Float64, loop: Bool): Delta`
- first で動いた後に second で動いた移動。
  `pub def compose(first: Delta, second: Delta): Delta`
- 2 つの移動を混ぜる（t = 0 で a・1 で b）。立ちとの混合は a に zero() を渡す。
  `pub def blend(a: Delta, b: Delta, t: Float64): Delta`
- 体の大きさを k 倍にした時の移動（長さだけが k 倍。向きの変化はそのまま）。有限でない k は 0。
  `pub def scaled(k: Float64, d: Delta): Delta`
- 向き heading の体が d だけ動く、ワールドの移動（y は 0）。heading は 0 で +Z・π/2 で +X（ラジアン）。動いた後の向きは heading + d#yaw。
  `pub def worldOffset(heading: Float64, d: Delta): Vec3.Vec3`

## Rot2 — `engine/src/core/Rot2.flix`
- 向き。中身は cos・sin の読む口からだけ見える。
  `pub type alias Rot2 = Rot2Of`
- 回っていない向き。
  `pub def identity(): Rot2`
- 組 (c, s) を長さ 1 に戻して向きにする（長さ 0・NaN・無限大の組は identity）。
  `pub def fromCosSin(c: Float64, s: Float64): Rot2`
- 度から作る（Doc の角度・ゲームの入口）。y が下向きの画面の座標では、正の角は時計回りに見える。
  `pub def fromDegrees(degrees: Float64): Rot2`
- ラジアンから作る。
  `pub def fromRadians(radians: Float64): Rot2`
- `pub def cos(r: Rot2): Float64`
- `pub def sin(r: Rot2): Float64`
- 角（ラジアン・[-π, π]）。描く口（Render の回転）へ渡す時に使う。
  `pub def toRadians(r: Rot2): Float64`
- 角（度・[-180, 180]）。
  `pub def toDegrees(r: Rot2): Float64`
- a だけ回した後に b だけ回した向き（角の足し算）。
  `pub def mul(a: Rot2, b: Rot2): Rot2`
- 逆に回す向き。
  `pub def inverse(r: Rot2): Rot2`
- 点 v を原点のまわりに r だけ回す。
  `pub def rotate(v: Vec2.Vec2, r: Rot2): Vec2.Vec2`
- a と b の間を t（0〜1）でなめらかにつなぐ（組を混ぜて長さ 1 に戻す）。描く時の補間に使う。
  `pub def nlerp(a: Rot2, b: Rot2, t: Float64): Rot2`

## Scene3d — `engine/src/scene3d/Scene3d.flix`
- 点光源。range より遠い所には届かない。intensity の読み方は場面の LightUnits で決まる:
  `pub type alias PointLight = { position = Vec3.Vec3, color = Color, intensity = Float64, range = Float64 }`
- 白・intensity 1 の点光源。ほかの値は `{ color = .., intensity = 2.0 | Scene3d.pointLight(p, range) }` の形で替える。
  `pub def pointLight(position: Vec3.Vec3, range: Float64): PointLight`
- 影の地図（段 C）。mapSize = 一辺の画素数・bias = 自分の面に影を落とさないための奥行きのずらし・
  `pub type alias ShadowMap = { mapSize = Int32, bias = Float64, pcfRadius = Int32, strength = Float64 }`
- スポットライト。position から target を向き、fovY（ラジアン・円錐の全体の角）の円錐の中だけを照らす。shadow が Some なら影を落とす（段 C）。
  `pub type alias SpotLight = { position = Vec3.Vec3, target = Vec3.Vec3, fovY = Float64, innerFovY = Option[Float64], color = Color, intensity = Float64, range = Float64, shadow = Option[ShadowMap] }`
- 白・intensity 1・range 10・影なし・innerFovY = None のスポットライト。
  `pub def spotLight(position: Vec3.Vec3, target: Vec3.Vec3, fovY: Float64): SpotLight`
- 太陽の光（平行光源。Unity・Unreal の Directional Light・Godot の DirectionalLight3D と同じ）。direction = 光が進む向き（長さは問わない。描く時に長さ 1 にする）・
  `pub type alias DirectionalLight = { direction = Vec3.Vec3, color = Color, intensity = Float64, shadow = Option[DirectionalShadow] }`
- 太陽の影（カスケード 1 段）。mapSize = 一辺の画素数（0 以下なら影なし）・bias と normalBias は world の長さ（m）・
  `pub type alias DirectionalShadow = { mapSize = Int32, bias = Float64, normalBias = Float64, pcfRadius = Int32, strength = Float64, distance = Float64, casterReach = Float64, snapCells = Int32, softness = Float64 }`
- 白・intensity 1・影なしの太陽。ほかの値は `{ intensity = 1.2, shadow = Some(Scene3d.directionalShadow()) | Scene3d.directionalLight(d) }` の形で替える。
  `pub def directionalLight(direction: Vec3.Vec3): DirectionalLight`
- mapSize 2048・bias 0.05 m・normalBias 1・pcfRadius 1・strength 0.8・distance 150 m・casterReach 200 m・snapCells 0・softness 0 の太陽の影。
  `pub def directionalShadow(): DirectionalShadow`
- 端末の区分ごとの太陽の影。Small（スマホ）= mapSize 1024・Medium と Large = 2048。ほかの欄は directionalShadow() と同じ。
  `pub def directionalShadowFor(sizeClass: Display.SizeClass): DirectionalShadow`
- 太陽の影の地図を描く材料。matrix = world → 光の clip（正射影・Float64）・frustum = 影を落とす物の間引き（matrix の箱）・
  `pub type alias SunShadowSetup = { matrix = Mat4.Mat4, frustum = Frustum.Frustum, mapSize = Int32, pcfRadius = Int32, strength = Float64, depthBias = Float64, normalShift = Float64, forward = Vec3.Vec3, distance = Float64, fadeWidth = Float64, radius = Float64, softnessScale = Float64 }`
- 点光源の影（光から見た 6 方向の深度を 1 枚の絵 atlas に並べる。Unity・Unreal の Shadow Atlas・Bevy の PointLightShadowMap に当たる）。
  `pub type alias PointShadowMap = { maxShadowedLights = Int32, mapSize = Int32, bias = Float64, normalBias = Float64, pcfRadius = Int32, strength = Float64 }`
- maxShadowedLights 4・mapSize 512・bias 0.05・normalBias 1・pcfRadius 1・strength 0.8 の点光源の影（pointShadowMapFor(Large) と同じ）。
  `pub def pointShadowMap(): PointShadowMap`
- 端末の区分ごとの点光源の影（PostStack.resolveQuality と同じく区分で重さを決める）。
  `pub def pointShadowMapFor(sizeClass: Display.SizeClass): PointShadowMap`
- 動かない点光源の影を前もってベイクした物（engine_tools の ShadowmaskBake.bake が書く JSON と絵。中身は Internal）。
  `pub type alias BakedShadows = Scene3d.Internal.Baked.Baked`
- 場面にベイクした影を付ける: 名前（withName）・材質・形・world がベイクした時と合う置いた物（instances と集まりの中）は、点光源の影の地図を読まずにベイクした値で受ける
  `pub def withBakedShadows(b: BakedShadows, scene: Scene3dCmd): Scene3dCmd`
- 光の量の読み方（Godot の Use Physical Light Units に当たる切り替え）。
  `pub enum LightUnits with Eq, ToString { case Legacy case Physical }`
- 距離のかすみ。目からの距離が near から far へ向かって color に寄る。
  `pub type alias DistanceFog = { color = Color, near = Float64, far = Float64 }`
- 場面全体の光。ambient = どこにでも当たる光の色・hemisphere = 上を向く面ほど明るくする量（0 で無し）・
  `pub type alias Environment3d = { ambient = Color, hemisphere = Float64, toonSteps = Int32, fog = Option[DistanceFog], background = Option[Color] }`
- 描く解像度。Native = 窓の画素で描く・Design = 設計の解像度で描いてから拡げる（ドット絵と画素の大きさをそろえる）。
  `pub enum Resolution with Eq { case Native case Design }`
- ディザの表（4×4 の画素の格子で繰り返す）。Psx = PS1 の GPU の表（−4〜3。5 ビットの色の 1 段の半分ほど揺らす）・
  `pub enum DitherPattern with Eq, ToString { case Psx case Bayer4x4 case Off }`
- PS1 風の描き方（PSX 風シェーダーの手。psxOff の値で全部切れる）。
  `pub type alias PsxLook = { colorDepth = Int32, dither = DitherPattern, ditherStrength = Float64, vertexSnap = Float64, affineTextureMapping = Float64 }`
- 全部切った PsxLook（Scene3d.scene の既定）。欄を書き替えて使う: `{ colorDepth = 5 | Scene3d.psxOff() }`。
  `pub def psxOff(): PsxLook`
- PS1 の GPU に近い値（15 ビットの色・PS1 の表のディザ・1 画素の頂点の揺れ・完全なアフィン）。大きな床と壁は流れが強いので affineTextureMapping を下げる。
  `pub def psxPreset(): PsxLook`
- 書き出す物。Color = 色・Depth = 目からの奥行きの灰色（near で黒・near + range で白。ピントの Pass の入力）。
  `pub enum Output { case Color case Depth({ near = Float64, range = Float64 }) }`
- uv が 0..1 の外へ出た時の読み方。Repeat = 繰り返す・Clamp = 端の色を伸ばす。
  `pub enum Wrap with Eq { case Repeat case Clamp }`
- 法線マップ。texture = 絵の名前（タンジェント空間・緑が絵の上）・strength = でこぼこの強さ（1 で絵のまま）。
  `pub type alias NormalMap = { texture = String, strength = Float64 }`
- 流れる法線マップの 1 通り。strength = でこぼこの強さ（NormalMap と同じ意味）・tiling = uv の倍率（0 より大きい）・scroll = 1 秒に uv がずれる量（uv × tiling の後に足す）。
  `pub type alias NormalLayer = { strength = Float64, tiling = Float64, scroll = Vec2.Vec2 }`
- 材質の映り込みの元。EnvironmentMap = 環境マップ（無ければ空の色）・ScreenSpace = 不透明の写しの上で反射の線を辿り、当たらない所だけ環境マップへ戻す。
  `pub enum Reflections with Eq, ToString { case EnvironmentMap case ScreenSpace }`
- 材質の中身。spec の Out の色 = 光を当てる前の色・params = spec の Param・
  `pub type alias MaterialFields = { spec = ShaderDoc.Spec, params = Map[String, Float64], cutout = Bool, emission = Option[ShaderDoc.Shade], normalMap = Option[NormalMap], heightDepth = Float64, wrap = Wrap, blend = Bool, doubleSided = Bool, emissionIntensity = Float64, metallicRoughness = Option[MetallicRoughness], metallicRoughnessShade = Option[ShaderDoc.Shade], shaderHash = Lazy[Int64], texReads = Lazy[List[(String, ShaderDoc.FilterMode)]], maxMipLevels = Int32, screenAoOnBlend = Bool, decal = Bool, occlusion = Option[Occlusion], cutoutThreshold = Float64, worldPositionOffset = Option[WorldPositionOffset], normalFlows = Option[(NormalLayer, Option[NormalLayer])], seesThrough = Lazy[Bool], readsOffset = Lazy[Bool], reflections = Reflections, thinSheet = Bool, transmissionFresnel = Bool, clearcoat = Option[Clearcoat], bumpField = Option[BumpField] }`
- 高さ場（ShaderDoc.Field）から GPU で画面空間微分法線を計算するプロシージャルバンプ（strength = 凹凸の強さ）。
  `pub type alias BumpField = { height = ShaderDoc.Field, strength = Float64 }`
- 頂点シェーダーが world の頂点を動かす量（Unreal の材質の World Position Offset）。Wind = 風で揺らす・Waves = Gerstner 波で揺らし、法線も波から出す。
  `pub enum WorldPositionOffset { case Wind(Wind) case Waves(Waves) case Motion(MultiMesh3d.Internal.Motion.Frame) }`
- Gerstner 波の組（水面・海）。1 組の基準の値から向き・長さ・高さの違う 4 本の波を導いて重ねる（Scene3d.Internal.Wind.waveRows の比）。
  `pub type alias Waves = { direction = Vec2.Vec2, wavelength = Float64, amplitude = Float64, speed = Float64, choppiness = Float64, vertexColorWeight = Bool }`
- 揺れの重み（0 = 動かない・1 = strength まで動く）。Height(h) = 形の座標（world の行列を掛ける前・骨つきは曲げた後）の y を h で割って 0..1 に丸めた値
  `pub enum WindWeight with Eq { case Height(Float64) case VertexColorRed }`
- 風の揺れ。direction = 地面の上の揺れる向き（world の (x, z)。長さは使わない・0 なら揺れない）・strength = 揺れの幅の上限（world の長さ）・frequency = 1 秒に揺れる回数（Hz）・
  `pub type alias Wind = { direction = Vec2.Vec2, strength = Float64, frequency = Float64, wavelength = Float64, weight = WindWeight }`
- 材質の AO の絵（glTF の occlusionTexture と同じ決まり: R = 光の届く割合・掛ける値 = 1 + strength × (R − 1)）。
  `pub type alias Occlusion = { texture = String, strength = Float64 }`
- 材質の上塗りの透明な光沢層（glTF の KHR_materials_clearcoat と同じ決まり: 絶縁体 F0 = 0.04 の 2 層目の鏡面と映り込みを載せ、下の層を Fresnel で抑える）。
  `pub type alias Clearcoat = { strength = Float64, roughness = Float64 }`
- 材質の金属っぽさ（metallic・0 で絶縁体・1 で金属）と粗さ（roughness・0 で鏡・1 でざらざら）。どちらも 0..1。
  `pub type alias MetallicRoughness = { metallic = Float64, roughness = Float64, texture = Option[String] }`
- 材質（閉じた型 — 欄を後から足しても、ゲームの書いた値が壊れない）。material から作り、with… で足す。
  `pub type alias Material3d = MaterialData`
- spec だけの材質（params 空・cutout なし・emission なし・法線マップなし・Repeat・不透明・表の面だけ）。
  `pub def material(spec: ShaderDoc.Spec): Material3d`
- 高さ場（ShaderDoc.Field）から GPU で法線を計算するバンプマップを付ける（Texture3d 不要・リアルタイム uniform 対応）。
  `pub def withBumpField(height: ShaderDoc.Field, strength: Float64, m: Material3d): Material3d`
- spec の Tex の絵を読む mip のレベルの数を levels までにする（1 以上に直す。1 なら縮んでも元の絵だけを読む）。
  `pub def withMaxMipLevels(levels: Int32, m: Material3d): Material3d`
- 一辺 tilePx の正方形のタイルを、tilePx の倍数の位置に詰めたアトラスで、隣のタイルを混ぜない mip のレベルの数（withMaxMipLevels へ渡す）。
  `pub def atlasMipLevelsFor(tilePx: Int32): Int32`
- 指定した値だけを上書きし、他のシェーダーパラメータと PBR の設定を保持する。
  `pub def withParamValues(values: List[(String, Float64)], m: Material3d): Material3d`
- spec の Param に渡す値（Unity のマテリアルの float の値を渡すのと同じ。渡さない名前は 0）。
  `pub def withParams(p: Map[String, Float64], m: Material3d): Material3d`
- on が真なら α が cutoutThreshold（既定 0.5）未満の画素を捨てる（深度も書かない）。
  `pub def withCutout(on: Bool, m: Material3d): Material3d`
- α が t 未満の画素を捨てる（cutout を真にする。t は 0..1 に丸める。glTF の alphaMode MASK の alphaCutoff と同じ決まり）。
  `pub def withAlphaCutoff(t: Float64, m: Material3d): Material3d`
- 頂点を風で揺らす（草・葉・旗）。world の頂点に windOffsetAt の量を足す（GL・WebGPU は頂点シェーダー・CPU の描き手は同じ式・時刻は場面の time）。
  `pub def withWind(w: Wind, m: Material3d): Material3d`
- 頂点を Gerstner 波で揺らし、法線も波の傾きから出す（海・湖の水面）。world の頂点に waveOffsetAt の量を足す（GL・WebGPU は頂点シェーダー・CPU の描き手は同じ式・時刻は場面の time）。
  `pub def withWaves(w: Waves, m: Material3d): Material3d`
- 波長 wavelength・高さ amplitude で +x へ進む波の組（速さ 1・とがり 1・頂点の色の重みなし）。{ direction = .. | Scene3d.waves(18.0, 0.35) } で替える。
  `pub def waves(wavelength: Float64, amplitude: Float64): Waves`
- 材質の波（withWaves で入れた値。無ければ None）。
  `pub def wavesOf(m: Material3d): Option[Waves]`
- 波 w が、world の位置 world（動かす前）・頂点の色の R・時刻 time の頂点を動かす量（GPU の頂点シェーダーと同じ式。浮かぶ物の高さは world + この量の y）。
  `pub def waveOffsetAt(w: Waves, world: Vec3.Vec3, vertexColorRed: Float64, time: Float64): Vec3.Vec3`
- 頂点を動かす量を外す（withWind・withWaves の前に戻す）。
  `pub def withoutWorldPositionOffset(m: Material3d): Material3d`
- 材質の風（withWind で入れた値。無ければ None）。
  `pub def windOf(m: Material3d): Option[Wind]`
- 草の板の既定の風（+x へ・幅 0.1・1 秒に 0.5 回・波の間隔 4・形の y = 1 で幅いっぱい）。{ strength = .. | defaultWind() } で替える。
  `pub def defaultWind(): Wind`
- 風 w が、形の座標 local・world の位置 world・頂点の色の R・時刻 time の頂点を動かす量 = (向きの x, 0, 向きの z) × strength × 重み k ×
  `pub def windOffsetAt(w: Wind, local: Vec3.Vec3, world: Vec3.Vec3, vertexColorRed: Float64, time: Float64): Vec3.Vec3`
- on が真なら半透明（窓ガラス・網・水面）: 色 = spec の色 × α + 下の色 × (1 − α)。深度は読むが書かない（奥の半透明も透けて見える）。
  `pub def withAlphaBlend(on: Bool, m: Material3d): Material3d`
- on が真なら裏の面も描く（ガラスの板・網・葉など、裏から見ても見える物）。裏の面は光の計算の法線を裏返す
  `pub def withDoubleSided(on: Bool, m: Material3d): Material3d`
- 葉、紙、布などの薄い両面材質。裏から届く直接光を拡散透過する。
  `pub def withThinSheet(m: Material3d): Material3d`
- 光の計算の後に足す、自分で光る色（かすみに沈まない）。名前は替えなくてよい（GL は spec と emission の中身の鍵でプログラムを引く）。
  `pub def withEmission(s: ShaderDoc.Shade, m: Material3d): Material3d`
- emission を外す（glb の emissive で光らせたくない時）。emissionIntensity も 1 に戻す。
  `pub def withoutEmission(m: Material3d): Material3d`
- emission を線形の量に戻した後に掛ける倍率 k（既定 1。Godot の emission_energy_multiplier・Unity の Emission Intensity と同じ分け方）。
  `pub def withEmissionIntensity(k: Float64, m: Material3d): Material3d`
- spec の名前だけを替える（知らせの文面・GL のプログラムの名前に出る）。木の違う材質に別の名前を付けなくてよい
  `pub def withSpecName(name: String, m: Material3d): Material3d`
- 金属っぽさ metallic と粗さ roughness を付ける（Unity の Standard・Godot の StandardMaterial3D と同じ 2 つの値。どちらも 0..1 に丸める）。
  `pub def withMetallicRoughness(metallic: Float64, roughness: Float64, m: Material3d): Material3d`
- metallic と roughness を絵 texture から読む（glTF の metallicRoughnessTexture と同じ決まり: B = metallic・G = roughness）。
  `pub def withMetallicRoughnessTexture(texture: String, m: Material3d): Material3d`
- metallic と roughness を色の場 shade で付ける（r = metallic・g = roughness・b は使わない。Godot の ShaderMaterial で METALLIC・ROUGHNESS を書くのに当たる）。
  `pub def withMetallicRoughnessShade(shade: ShaderDoc.Shade, m: Material3d): Material3d`
- metallic と roughness を外す（glb の材質を今までのマットな絵に戻す時）。AO の絵（withOcclusionTexture）も描かなくなる（欄は残り、また付ければ描く）。
  `pub def withoutMetallicRoughness(m: Material3d): Material3d`
- AO の絵 texture（R = 光の届く割合）を付ける（glTF の occlusionTexture。strength は 0..1 に丸める）。metallicRoughness を持つ材質の時だけ描き
  `pub def withOcclusionTexture(texture: String, strength: Float64, m: Material3d): Material3d`
- 法線マップを 1 通り、止めて読む（withNormalLayers の流れは外す。後に呼んだ方が勝つ）。
  `pub def withNormalMap(n: NormalMap, m: Material3d): Material3d`
- RGB に接線空間の法線、α に高さ（白が表面、黒が底）を入れた 1 枚のテクスチャを使う。
  `pub def withHeightMap(n: { texture = String, strength = Float64, depth = Float64 }, m: Material3d): Material3d`
- 法線マップの絵 texture（1 枚）を、倍率と流れの違う 1 通り a と、あれば 2 通り目 b で重ねて流す（水・溶岩・川・同じ絵の細かい凹凸）。
  `pub def withNormalLayers(texture: String, a: NormalLayer, b: Option[NormalLayer], m: Material3d): Material3d`
- 映り込みの元を替える（濡れた床・磨いた床・氷・水面）。ScreenSpace は withMetallicRoughness の付いた材質だけに効き、写しの上で反射の線を辿る。
  `pub def withReflections(reflections: Reflections, m: Material3d): Material3d`
- 上塗りの透明な光沢層（クリアコート・車の塗装・漆・ニス・濡れた艶）を付ける（Godot clearcoat / Unity Lit Coat Mask / Bevy clearcoat / glTF KHR_materials_clearcoat）。
  `pub def withClearcoat(strength: Float64, roughness: Float64, m: Material3d): Material3d`
- 上塗りの透明な光沢層を外す。
  `pub def withoutClearcoat(m: Material3d): Material3d`
- `pub def withWrap(w: Wrap, m: Material3d): Material3d`
- 材質の中身を読む（GL・CPU・鍵が使う）。
  `pub def materialFieldsOf(m: Material3d): MaterialFields`
- 単色の不透明 3D 材質（Godot StandardMaterial3D・Unity Standard Material・Bevy StandardMaterial の単色版）。
  `pub def solidMaterial(color: Color): Material3d`
- 自分で光る単色の 3D 材質（クリスタル・松明・ネオンなど。ブルームと組み合わせる）。
  `pub def emissiveMaterial(color: Color, intensity: Float64): Material3d`
- 絵 1 枚 × 頂点の色の材質（絵の r・g・b に VertexColor の r・g・b を掛け、α は絵の α）。filter = 絵の読み方（ドット絵なら Nearest）。
  `pub def texturedMaterial(texture: String, filter: ShaderDoc.FilterMode): Material3d`
- 置いた物の中身。mesh = 形・world = 形の座標 → world の行列・tint = 頂点の色に掛ける色・material = 材質（None なら頂点の色）・
  `pub type alias InstanceFields = { mesh = Mesh3d.Mesh3d, world = Mat4.Mat4, tint = Color, material = Option[Material3d], pose = Option[Pose3d.Pose3d], lightmap = Option[Lightmap], name = String, ditherOpacity = Float64, castShadows = Bool }`
- 3D のベイクした光（Blender などで前もって計算した光の絵。2D の Light.lightMapPass とは別）。
  `pub type alias Lightmap = { texture = String, colorSpace = Texture3d.ColorSpace, intensity = Float64, maxLevels = Int32, uvRect = Rect2.Rect2 }`
- 置いた物（閉じた型 — 欄を後から足しても、ゲームの書いた値が壊れない）。
  `pub type alias Instance3d = InstanceData`
- 形を world の行列で置く（tint 白・材質なし）。
  `pub def meshInstance(mesh: Mesh3d.Mesh3d, world: Mat4.Mat4): Instance3d`
- `pub def withTint(c: Color, i: Instance3d): Instance3d`
- 子を親の座標系に置く。材質・姿勢・名前・影の指定は引き継ぐ。
  `pub def withParent(parent: Mat4.Mat4, child: Instance3d): Instance3d`
- 置いた物を画素の模様で透かす（スクリーンドア）。o = 残す画素の割合（0..1 に丸める・1 で全部描く・0 で色の pass に描かない）。
  `pub def withDitherOpacity(o: Float64, i: Instance3d): Instance3d`
- 置いた物が影の地図（太陽・スポット・点光源）に描かれるかを決める（既定 真）。偽の物は色の pass・奥行きの場面には今どおり描く。
  `pub def withInstanceCastShadows(on: Bool, i: Instance3d): Instance3d`
- `withDitherOpacity(o)` が捨てる画素だけを残す（見える割合 1 − o）。引数 o は**相手に渡した値**なので、渡す向きに注意。
  `pub def withDitherComplement(o: Float64, i: Instance3d): Instance3d`
- `pub def withMaterial(m: Material3d, i: Instance3d): Instance3d`
- 置いた物に名前を付ける（F8 で 3D の場面の中を囲むと、注釈のチケットにこの名前が出る。絵は変わらない）。
  `pub def withName(name: String, i: Instance3d): Instance3d`
- ジョイントの行列で曲げる（mesh にジョイントの重みが無ければ描く時に無視される）。
  `pub def withPose(p: Pose3d.Pose3d, i: Instance3d): Instance3d`
- 描く時に曲げる Pose（GL と CPU が同じ判定に使う）。None ならバインドポーズのまま描く:
  `pub def skinningOf(i: Instance3d): Option[Pose3d.Pose3d]`
- 置いた物の中身を読む（GL・CPU・鍵が使う）。
  `pub def instanceFieldsOf(i: Instance3d): InstanceFields`
- 置いた物の world の境界（形の境界の 8 つの角を world で写した物を囲む AABB）。
  `pub def worldBoundsOf(i: Instance3d): Option[Mesh3d.Bounds]`
- 描き手が視錐台 f の外として描かなくてよい物か（迷ったら偽 = 描く）。GL と CPU と影の地図が同じ判定を使う。
  `pub def isOutsideFrustum(f: Frustum.Frustum, i: Instance3d): Bool`
- ビルボードが視錐台 f の外か（外接球で見る。半径 = (size.x × max(|anchor.x|, |1 − anchor.x|), size.y × 同じ y) の長さ）。
  `pub def isBillboardOutsideFrustum(f: Frustum.Frustum, b: Billboard3d): Bool`
- 場面の縦横の比（幅 / 高さ。高さは 1e-6 未満にしない）。GL と CPU の射影の行列と視錐台が同じ値を使う。
  `pub def aspectOf(scene: Scene3dCmd): Float64`
- 場面のカメラで見る視錐台（縦横の比は aspectOf。GL と CPU が同じ物を使う）。
  `pub def frustumOf(scene: Scene3dCmd): Frustum.Frustum`
- lightmap を読む mip のレベルの数の上限の既定（レベル 0〜3。UV の島の間が 16 px の lightmap に合う）。
  `pub def lightmapMaxLevels(): Int32`
- UV の島の間の px（読み込んだ lightmap の絵の上で）から、読む mip のレベルの数の上限を決める（1 以上）。
  `pub def lightmapLevelsForGap(gapPx: Int32): Int32`
- colorSpace = Srgb・intensity = 1・maxLevels = lightmapMaxLevels()・uvRect = 絵の全部（位置 (0, 0)・大きさ (1, 1)）の lightmap。ほかの値は { intensity = 2.0 | Scene3d.lightmap(name) } の形で替える。
  `pub def lightmap(texture: String): Lightmap`
- 置いた物にベイクした光を付ける（2 本目の uv で読む）。付けた物は環境光と hemisphere を足さず、動く光（点光源・スポット）は足す。
  `pub def withLightmap(lm: Lightmap, i: Instance3d): Instance3d`
- 描く時に使う lightmap（使える時だけ Some。intensity の負・NaN・無限は 0 に・maxLevels は 1 以上に直す）。GL・CPU・描き出しの鍵はこれだけを読む。
  `pub def lightmapOf(i: Instance3d): Option[Lightmap]`
- ビルボードの中身。texture と sourceRect = 貼る絵（テクスチャの px）・position = 立てる world の点・
  `pub type alias BillboardFields = { texture = String, sourceRect = Rect2.Rect2, position = Vec3.Vec3, size = Vec2.Vec2, anchor = Vec2.Vec2, tint = Color, lit = Bool, castShadows = Bool, receiveShadows = Bool, shadowCasterScale = Vec2.Vec2 }`
- 深度つきのビルボード（ドット絵を 3D に立てる。閉じた型 — 欄を後から足してもゲームの値が壊れない）。
  `pub type alias Billboard3d = BillboardData`
- anchor 足元の真ん中・tint 白・光を当てる・影を落とさない・影を受けない。
  `pub def billboard(texture: String, sourceRect: Rect2.Rect2, position: Vec3.Vec3, size: Vec2.Vec2): Billboard3d`
- 太陽の影の地図に描く（Unity の Cast Shadows・Godot の cast_shadow）。地図の中では、同じ大きさの板を地面に垂直に立て、
  `pub def withCastShadows(on: Bool, b: Billboard3d): Billboard3d`
- 影の地図に描く板の大きさの倍率（x = 幅・y = 高さ。既定 (1, 1)）。見えている板は変えず、影だけを細く・短くする
  `pub def withShadowCasterScale(scale: Vec2.Vec2, b: Billboard3d): Billboard3d`
- 太陽の影を受ける（Unity の Receive Shadows）。lit の時だけ効く。受ける点は絵の中の高さごとに 1 つ（billboardShadowPointOf）で、
  `pub def withReceiveShadows(on: Bool, b: Billboard3d): Billboard3d`
- `pub def withAnchor(a: Vec2.Vec2, b: Billboard3d): Billboard3d`
- `pub def withBillboardTint(c: Color, b: Billboard3d): Billboard3d`
- 光とかすみを当てない（炎・光る目）。
  `pub def unlit(b: Billboard3d): Billboard3d`
- ビルボードの中身を読む（GL・CPU・鍵が使う）。
  `pub def billboardFieldsOf(b: Billboard3d): BillboardFields`
- 各バックエンドが対応するマテリアルだけをコンパイルするための言語。
  `pub enum RayLanguage with Eq { case Glsl case Wgsl }`
- source の sampleVolume は局所座標・秒・発光倍率・刻み幅を受け取る。seed と parameters は配置ごとの値。
  `pub type alias RayVolume = { name = String, source = String, language = RayLanguage, seed = Int32, parameters = Vector[Float64], steps = Int32, world = Mat4.Mat4, low = Vec3.Vec3, high = Vec3.Vec3, time = Float64, density = Float64, emission = Float64, tint = Color }`
- 場面 1 つ。size = 描き物の大きさ（位置は PlacedItem の at。Shader 面と同じ決まり）・zIndex = 2D の並びの中の重なり順・
  `pub type alias Scene3dCmd = { size = Vec2.Vec2, camera = Camera3d.Camera3d, instances = List[Instance3d], groups = List[StaticGroup], multiMeshes = List[MultiMesh3d.MultiMesh3d], billboards = List[Billboard3d], pointLights = List[PointLight], spotLights = List[SpotLight], directionalLight = Option[DirectionalLight], environment = Environment3d, resolution = Resolution, output = Output, zIndex = Int32, time = Float64, textures = List[Texture3d.Texture3d], sky = Option[Sky3d], environmentMap = Option[EnvironmentMap], unitsPerMeter = Float64, pointShadows = Option[PointShadowMap], lightUnits = LightUnits, psx = PsxLook, screenInputs = Option[ScreenInputs], bakedShadows = Option[BakedShadows], maxPointLights = Option[Int32], rayVolumes = List[RayVolume], volumeDivisor = Int32, shaderParams = Map[String, Float64] }`
- 画面の上の技（SSAO）の入力（閉じた型。作るのは Scene3d.screenInputs）。
  `pub type alias ScreenInputs = ScreenInputsData`
- ScreenInputs の中身。depth = 奥行きの Pass の名前（R32Float・赤が目からの距離 / depthRange）・depthRange = その range（Scene3d.Internal.ScreenInputs.depthRangeOf）・
  `pub type alias ScreenInputsFields = { depth = String, depthRange = Float64, ambientOcclusion = Option[ScreenEffects3d.AmbientOcclusion], show = Option[ScreenEffects3d.ScreenDebug], reflections = Bool }`
- 画面の上の技の入力を作る（PostStack が奥行きを描く場面に入れる。ゲームは呼ばない — PostStack.withAmbientOcclusion を使う）。
  `pub def screenInputs(fields: ScreenInputsFields): ScreenInputs`
- PostStack の描き先が HDR のとき、先読みでも同じ形式のパイプラインを用意する。
  `pub def screenInputsForTarget(fields: ScreenInputsFields, hdr: Bool): ScreenInputs`
- `pub def isHdrTarget(s: ScreenInputs): Bool`
- s の中身。
  `pub def screenInputsFieldsOf(s: ScreenInputs): ScreenInputsFields`
- 空の場面（環境光は白・光なし・かすみなし・地の色なし・Native・色を書き出す・zIndex 0・時刻 0・絵なし・空なし・1 m = 1・点光源の影なし・Legacy の光・PS1 風は切る）。
  `pub def scene(camera: Camera3d.Camera3d, size: Vec2.Vec2): Scene3dCmd`
- 場面の材質の全部で共通の値（目の位置・灯り・時刻）を足す。材質の Field.Param は、材質の値（withParams）→ 場面の値 → 0 の順に引く。
  `pub def withShaderParams(params: Map[String, Float64], scene: Scene3dCmd): Scene3dCmd`
- 動かない物の集まりの中身。name = 診断と知らせに出す名前・items = (鍵, 置いた物) の並び・removed = 描かない物の鍵（withoutItems）・
  `pub type alias StaticGroupFields = { name = String, items = List[(String, Instance3d)], removed = Set[String], tint = Color }`
- 動かない物の集まり（Unity の Static・Unreal の Mobility = Static に当たる）。場面の groups に載せると、中の物は instances と同じ絵で描かれ、
  `pub type alias StaticGroup = StaticGroupData`
- name の集まり（items の鍵は集まりの中で重ならない物にする。withoutItems が鍵で外す）。
  `pub def staticGroup(name: String, items: List[(String, Instance3d)]): StaticGroup`
- 同じ種類の固定物をまとめて置く。読み込み時に 1 回作り、毎フレーム scene |> addStreet のように適用する。
  `pub def placeMany(prototype: k -> { mesh = Mesh3d.Mesh3d, material = Material3d }, rows: List[{ kind = k, at = Vec3.Vec3 }]): (Scene3dCmd -> Scene3dCmd) with Order[k]`
- keys の鍵の物を描かない集まり（前に外した鍵に足す）。外す物を変えたコマは、描き手が持ち越しを作り直す。
  `pub def withoutItems(keys: Set[String], g: StaticGroup): StaticGroup`
- 中の物の tint に c を掛ける集まり（前の withGroupTint の色は置き換える）。色は毎コマ変えてよい（描き手は持ち越しを作り直さず、1 体ごとの色だけを上げ直す）。
  `pub def withGroupTint(c: Color, g: StaticGroup): StaticGroup`
- 集まりの中身を読む（描き手が使う）。
  `pub def staticGroupFieldsOf(g: StaticGroup): StaticGroupFields`
- 集まりの描く物（外した鍵の物を除き、tint を掛けた物・来た順）。
  `pub def groupInstancesOf(g: StaticGroup): List[Instance3d]`
- 場面の描く物の全部（instances の後ろに groups の物を集まりの順に、その後ろに multiMeshes の物を 1 体ずつ）。CPU の描き手と描き出しが描く（GL と WebGPU は groups と multiMeshes を別に持つ）。
  `pub def instancesOf(scene: Scene3dCmd): List[Instance3d]`
- 環境マップの箱。室内の壁の位置（world）。min・max = 箱の対角の 2 点・center = 絵を撮った点（景色の向きの中心）。
  `pub type alias EnvironmentBox = { min = Vec3.Vec3, max = Vec3.Vec3, center = Vec3.Vec3 }`
- 環境マップの中身。texture = 場面の textures の絵の名前（Texture3d.name）・intensity = 線形の量に戻した後に掛ける倍率・
  `pub type alias EnvironmentMapFields = { texture = String, intensity = Float64, box = Option[EnvironmentBox], asBackground = Bool, colorSpace = Texture3d.ColorSpace, skyContribution = Float64, irradiance = Option[SphericalHarmonics.SphericalHarmonics], textureIrradiance = Lazy[Option[SphericalHarmonics.SphericalHarmonics]] }`
- 周りの景色のパノラマの絵（閉じた型 — 欄を後から足しても、ゲームの書いた値が壊れない）。environmentMap から作り、with… で足す。
  `pub type alias EnvironmentMap = EnvironmentMapData`
- 正距円筒（横 2：縦 1）のパノラマの絵 texture を景色にする。絵は Scene3dCmd の textures にも載せる（"tex3d:" の名前）。
  `pub def environmentMap(texture: Texture3d.Texture3d): EnvironmentMap`
- 拡散の光（ambient）を景色から求めた光へ混ぜる割合 k（Godot の ambient_light_sky_contribution）。0..1 に丸め、NaN は 0。既定 0（ambient のまま）。
  `pub def withSkyContribution(k: Float64, e: EnvironmentMap): EnvironmentMap`
- 景色の拡散の光を外から渡す（前に求めた SH を JSON で持つ・空の色から作る時。Filament の IndirectLight.irradiance）。絵から求める物より先に使う。
  `pub def withIrradiance(sh: SphericalHarmonics.SphericalHarmonics, e: EnvironmentMap): EnvironmentMap`
- 映り込みの強さの倍率（線形の量に戻した後に掛ける。0 で映り込み無し。負・NaN は 0 として描く）。
  `pub def withEnvironmentIntensity(k: Float64, e: EnvironmentMap): EnvironmentMap`
- 室内の壁の補正（Box Projection）。跳ね返りの線を点から伸ばして箱の内側の面と交わる点を、center から見た向きで絵を読む。
  `pub def withEnvironmentBox(box: EnvironmentBox, e: EnvironmentMap): EnvironmentMap`
- 真なら、何も描かれない画素に景色の絵を空として描く（屋外の景色の絵向き。向きは映り込みと同じ・段 0 で読み、強さも掛かる。sky があればそちらが勝つ）。
  `pub def withEnvironmentAsBackground(on: Bool, e: EnvironmentMap): EnvironmentMap`
- 環境マップの中身を読む（GL・CPU・鍵が使う）。intensity は描き手が environmentIntensityOf で直した値を読む。
  `pub def environmentMapFieldsOf(e: EnvironmentMap): EnvironmentMapFields`
- 空の中身。zenith = 真上の色・horizon = 地平の色・ground = 真下の色・curve = 地平から真上（真下）へ向かう色の寄り方
  `pub type alias SkyFields = { zenith = Color, horizon = Color, ground = Color, curve = Float64, sun = Option[SkySun] }`
- 空の太陽。direction = 光が進む向き（DirectionalLight の direction と同じ値をそのまま渡す。円盤は −direction の向きに出る・長さは問わない・0 なら描かない）・
  `pub type alias SkySun = { direction = Vec3.Vec3, angularDiameter = Float64, color = Color, intensity = Float64, glow = Float64, glowSpread = Float64 }`
- 3D の場面の空（閉じた型 — 欄を後から足しても、ゲームの書いた値が壊れない）。gradientSky から作り、with… で替える。
  `pub type alias Sky3d = SkyData`
- 上下のグラデーションの空（曲がり 1）。目から見た向き d の色は、d.y ≥ 0 なら horizon と zenith の間を d.y^curve で、
  `pub def gradientSky(zenith: Color, horizon: Color, ground: Color): Sky3d`
- 地平から真上・真下へ向かう色の寄り方を替える。0 以下・NaN・無限は 1 として描く（skyCurveOf）。
  `pub def withSkyCurve(curve: Float64, s: Sky3d): Sky3d`
- 夕焼けの太陽の既定（円盤の直径 2 度・暖かい白・円盤は 8 倍・にじみ 0.6 倍で 12 度で半分）。{ intensity = 4.0 | Scene3d.skySun(d) } の形で替える。
  `pub def skySun(direction: Vec3.Vec3): SkySun`
- 空に太陽の円盤とにじみを描く。円盤とにじみは空の色に足し、Reflections.ScreenSpace の材質の映り込み（写しで当たらない所）にも出る。
  `pub def withSkySun(sun: SkySun, s: Sky3d): Sky3d`
- 空の中身を読む（GL・CPU・鍵が使う）。
  `pub def skyFieldsOf(s: Sky3d): SkyFields`
- 画素の向きを組む材料（場面のカメラから 1 回だけ作る）。forward = 画面の真ん中の画素の向き（レンズシフトが 0 なら見ている向き。長さは 1 とは限らない）・right = 画面の右の向き × tan(fovY / 2) × 縦横の比・
  `pub type alias SkyBasis = { forward = Vec3.Vec3, right = Vec3.Vec3, up = Vec3.Vec3 }`
- 1 つの場面で計算する点光源の上限。
  `pub def maxPointLights(): Int32`
- 1 つの場面で計算するスポットライトの上限。
  `pub def maxSpotLights(): Int32`
- シャドウマップの一辺（px）、PCF の半径（px）、影を落とす点光源数の上限。描画時に自動で制限する。
  `pub def shadowLimits(): { mapSize = Int32, pcfRadius = Int32, pointLights = Int32 }`
- SizeClass に応じた点光源の上限予算（Small = 2・Medium = 4・Large = 8）。
  `pub def pointLightBudgetFor(sizeClass: Display.SizeClass): Int32`
- `pub def withMaxPointLights(limit: Int32, cmd: Scene3dCmd): Scene3dCmd`
- `pub def droppedLightsOf(cmd: Scene3dCmd): { points = Int32, spots = Int32 }`
- 1 コマに描く 3D の場面の列で上限を超えた光の本数の合計（points = 点光源・spots = スポット。droppedLightsOf の和）。
  `pub def droppedLightsOfScenes(scenes: List[RenderCmd]): { points = Int32, spots = Int32 }`
- Shader 効果へ渡す場面 1 つ。at = 描き物の左上（画面の px）・clip = 切り抜く矩形（画面の px）。
  `pub type alias RenderCmd = { at = Vec2.Vec2, clip = Option[Rect2.Rect2], scene = Scene3dCmd }`
- 描き手へ渡す、先に GPU へ上げる物の宣言（App.withPreload3d）。key = 中身を決める全入力をまとめた字・
  `pub type alias PreloadCmd = { key = DrawCmd.StaticKey, instances = Unit -> List[Instance3d], textures = Unit -> List[Texture3d.Texture3d], variants = List[PreloadVariant], groups = Unit -> List[StaticGroup], scenes = Unit -> List[Scene3dCmd] }`
- textures・variants・groups・scenes が空の宣言（`{ textures = () -> .. | Scene3d.preloadCmd(key, instances) }` で替える）。
  `pub def preloadCmd(key: DrawCmd.StaticKey, instances: Unit -> List[Instance3d]): PreloadCmd`
- 先に上げる宣言の進み具合。total = 作る物の数（集まり × 場面）・done = そのうち作り終えた数。全部済めば done == total
  `pub type alias PreloadProgress = { done = Int32, total = Int32 }`
- 作る物の無い進み具合（0 と 0。済んでいる）。
  `pub def noPreload(): PreloadProgress`
- 進み具合 p が全部済んでいるか。
  `pub def isPreloaded(p: PreloadProgress): Bool`
- 先に組むシェーダーの変種（場面の設定で決まる版）。pointShadows = 点光源の影を引く版（場面の pointShadows が Some・描き手の鍵の +ps）・
  `pub type alias PreloadVariant = { pointShadows = Bool, physicalUnits = Bool, psx = Bool, skyIrradiance = Bool, ambientOcclusion = Bool, bakedShadows = Bool, softShadows = Bool }`
- 場面 scene を描く時に描き手が組む変種（先に上げる宣言に、遊びで出す場面の設定から渡す）。
  `pub def preloadVariantOf(scene: Scene3dCmd): PreloadVariant`

## Scene3d.Backend — `engine/src/scene3d/Scene3d/Backend.flix`
- スポットの円錐の縁の cos（GL と CPU が同じ物を使う）。cone = smoothstep(outerCos, innerCos, dot(−l, スポットの向き))。
  `pub def spotConeOf(spot: SpotLight): { outerCos = Float64, innerCos = Float64 }`
- 描く時に使う太陽（使える時だけ Some。direction は長さ 1 にした光の進む向き）。GL・CPU・描き出しの鍵はこれだけを読む。
  `pub def directionalLightOf(scene: Scene3dCmd): Option[DirectionalLight]`
- 太陽を使わない理由（1 行）。使える時と、太陽が無い時は None。毎コマ通るので、呼ぶ側が鍵（"@sun:direction"）ごとに初回 1 回だけ出す
  `pub def directionalLightWarning(scene: Scene3dCmd): Option[String]`
- 太陽の光（directionalLightOf の値）が、点から光源へ向かう向き（長さ 1）と、線形の量にした color × intensity。GL の uniform と CPU の引数に同じ値を入れる。
  `pub def sunTermsOf(l: DirectionalLight): { toward = Vec3.Vec3, color = Vec3.Vec3 }`
- 太陽の影の地図の約束（GL と CPU で同じ。スポットの shadowMatrix の判定 1〜4 と同じ読み方で、行列だけ正射影）:
  `pub def directionalShadowOf(scene: Scene3dCmd): Option[SunShadowSetup]`
- 材質の絵を段の数 textureLevels の絵で読む時の段の数（GL の uniform・WebGPU の values・CPU の描き手が同じ数を使う）。
  `pub def materialMipLevelsOf(m: MaterialFields, textureLevels: Int32): Int32`
- 材質 m が読む絵の (名前, 補間) の組（ShaderDoc.materialTexReads と同じ並び・上限で切る前）。材質の値ごとに 1 回だけ数える。
  `pub def materialTexReadsOf(m: MaterialFields): List[(String, ShaderDoc.FilterMode)]`
- 材質 m の Field.Param の名前 name に渡す値。材質の値 → 場面の値 shared（Scene3dCmd#shaderParams）→ 0 の順（3 つの描き手が同じ物を呼ぶ）。
  `pub def paramOf(name: String, m: MaterialFields, shared: Map[String, Float64]): Float64`
- 描き手が uCutout に入れる値: cutout なら境の α・cutout でなければ 0（GL・WebGPU・CPU の描き手が同じ値を使う）。
  `pub def cutoutUniformOf(m: MaterialFields): Float64`
- cutoutThreshold の既定（Scene3d.material が入れる値）。
  `pub def defaultCutoutThreshold(): Float64`
- 材質の AO を描くか（AO の絵と metallicRoughness の両方を持つ）。真なら metallicRoughnessShade の b が AO の値（描き手は b を読む）。
  `pub def hasMaterialOcclusion(f: MaterialFields): Bool`
- 描き手がクリアコートの段を描くか（withMetallicRoughness が付いていて、clearcoat の強さが 0 より大きい時だけ真）。
  `pub def hasClearcoat(m: MaterialFields): Bool`
- 描き手が uClearcoat に入れる値 (strength, roughness)（GL・WebGPU・CPU の描き手が同じ値を使う）。
  `pub def clearcoatUniformOf(m: MaterialFields): (Float64, Float64)`
- 1 つの材質が読める (テクスチャ名, 補間) の組の上限（ShaderDoc.materialTexReads の並びの前から。法線マップは別枠）。
  `pub def maxMaterialTextures(): Int32`
- 色の pass に描かない物か（ditherOpacity が 0 以下か 2 以上。影の地図には描く）。GL・WebGPU・CPU の描き手が同じ判定を使う。
  `pub def isDitheredOutFields(r: InstanceFields): Bool`
- 描き先の左上を 0 とする画素 (x, y) を、割合 opacity の物で残すか（GPU の frag の discard と同じ式）。
  `pub def ditherKeepsPixel(x: Int32, y: Int32, opacity: Float64): Bool`
- skinningOf がジョイントの数の食い違いでバインドポーズへ落とす時の、知らせる 1 行（落とさない時は None）。
  `pub def skinningWarning(i: Instance3d): Option[String]`
- 置いた物の、描く順を決める点（world の境界の真ん中。骨つきと頂点の無い形は world の原点）。
  `pub def drawCenterOf(r: InstanceFields): Vec3.Vec3`
- 半透明の物を描く順に並べる（drawCenterOf が目 eye から遠い順・同じ距離なら並びの前）。GL と CPU が同じ物を使う。
  `pub def blendOrderOf(eye: Vec3.Vec3, fieldsOf: a -> InstanceFields, xs: List[a]): List[a]`
- 半透明の材質（withAlphaBlend）が付いた置いた物か。
  `pub def isBlendedFields(r: InstanceFields): Bool`
- isOutsideFrustum の本体（置いた物の中身から。CPU の描き手が使う）。
  `pub def isOutsideFrustumFields(f: Frustum.Frustum, r: InstanceFields): Bool`
- `pub def isBeyondFog(eye: Vec3.Vec3, fogFar: Float64, i: Instance3d): Bool`
- スポットの影の地図を描く目の視錐台（縦横の比は 1）。目に見えない物も影は落とすので、影の地図はこちらで間引く。
  `pub def shadowFrustumOf(spot: SpotLight): Frustum.Frustum`
- lightmapOf の本体（置いた物の中身から。描き出しの鍵が使う）。
  `pub def lightmapOfFields(f: InstanceFields): Option[Lightmap]`
- 付けたのに使わない理由（1 行）。理由が重なる時は 1 行だけ（材質が無い → 骨つき → 2 本目の uv が無い → tex3d: でない の順）。
  `pub def lightmapWarning(i: Instance3d): Option[String]`
- 置いた物が読む絵の名前（材質の tex 場と emission・法線マップ・使える lightmap）。材質の絵の上限（maxMaterialTextures）で切らずに全部。
  `pub def textureNamesOf(i: Instance3d): List[String]`
- 影の地図に描く時の板（size に shadowCasterScale を掛けた物）。描き手は影の地図にこの値を描く。
  `pub def shadowCasterFieldsOf(f: BillboardFields): BillboardFields`
- 影の地図に描くビルボードの板の横の向き（長さ 1・水平）。toward = 点から太陽への向き・fallback = 太陽が真上の時の向き（カメラの right）。
  `pub def billboardShadowRightOf(toward: Vec3.Vec3, fallback: Vec3.Vec3): Vec3.Vec3`
- 場面の太陽の影の地図に描くビルボードの板の横の向き（太陽の無い場面はカメラの right。roll は 0 として）。GL・WebGPU・CPU の描き手がこれ 1 つを読む。
  `pub def billboardShadowRightOfScene(scene: Scene3dCmd): Vec3.Vec3`
- ビルボードが太陽の影を受ける点: 絵の中の縦の位置 v（0 = 絵の上・1 = 絵の下）の、影の地図に描いた板の真ん中の縦の線の上の点を、
  `pub def billboardShadowPointOf(f: BillboardFields, toward: Vec3.Vec3, v: Float64): Vec3.Vec3`
- 影を受ける点を板から水平に離す長さ（板の幅の半分）。billboardShadowPointOf が太陽の高さで割って太陽の方へ進める。
  `pub def billboardShadowOffsetOf(f: BillboardFields): Float64`
- billboardShadowPointOf が割る、太陽への向きの水平の長さの下限（太陽の高さ約 75.5°）。GLSL・WGSL の字にも同じ数を書く。
  `pub def billboardShadowMinFlat(): Float64`
- 太陽の影の地図に描くビルボード（castShadows が真で、影を落とす物の視錐台 frustum の中の物。来た順）。大きさは shadowCasterFieldsOf の物。
  `pub def shadowCastingBillboardsOf(frustum: Frustum.Frustum, scene: Scene3dCmd): List[BillboardFields]`
- 場面に描く物が 1 つでもあるか（集まりは外していない鍵が 1 つでもあるか・MultiMesh は 1 体でもあるか。先頭で止まり、描く物の列を作らない。描き手が影を落とすかを決める）。
  `pub def hasDrawnInstance(scene: Scene3dCmd): Bool`
- 描く時に使う強さ（負・NaN・無限は 0）。GL と CPU が同じ値を使う。
  `pub def environmentIntensityOf(e: EnvironmentMap): Float64`
- 場面の環境マップが読む絵の名前（無ければ空）。描き出しが読む絵の組・描き出しの鍵の絵の一覧は、材質の絵（textureNamesOf）とこれから数える。
  `pub def environmentTextureNamesOf(scene: Scene3dCmd): List[String]`
- 空の代わりに背景へ景色を描く時の環境マップ（asBackground が真で、sky が無い時だけ Some。sky があれば sky が勝つ）。
  `pub def backgroundEnvironmentOf(scene: Scene3dCmd): Option[EnvironmentMap]`
- 描き手が空として塗る物（sky があれば sky・無くて景色を背景に描くなら黒の空 — 色は景色の絵が上書きするので使われない）。
  `pub def drawnSkyOf(scene: Scene3dCmd): Option[Sky3d]`
- 環境マップの箱の 3 点を GL の uniform と CPU の引数に渡す形にそろえる（min と max は軸ごとに小さい方を min に）。
  `pub def environmentBoxOf(b: EnvironmentBox): EnvironmentBox`
- 描く時に使う曲がり（0 以下・NaN・無限は 1）。GL と CPU が同じ値を使う。
  `pub def skyCurveOf(s: Sky3d): Float64`
- 場面 scene のカメラと縦横の比（aspectOf）で、空の画素の向きを組む材料を作る。GL と CPU が同じ物を使う。
  `pub def skyBasisOf(scene: Scene3dCmd): SkyBasis`
- NDC の点 ndc（−1..1・y は上へ）を通って目から伸びる向き（長さ 1）。
  `pub def skyDirectionOf(b: SkyBasis, ndc: Vec2.Vec2): Vec3.Vec3`
- sky と environment の background が両方 Some の時の、知らせる 1 行（background は使わない）。毎コマ通るので呼ぶ側が初回 1 回だけ出す。
  `pub def skyWarning(scene: Scene3dCmd): Option[String]`
- スポットライトから見たカメラ（影の地図を描く目）。位置から target を向き、fovY の角で見る。far は max(2, range)・near は min(1, far / 100)。
  `pub def shadowCamera(spot: SpotLight): Camera3d.Camera3d`
- スポットの影の判定で地図の値と比べる時に引く値（ShadowMap の bias を、shadowCamera の near で縮めた物）。GL・WebGPU・CPU の描き手がこの値を使う。
  `pub def spotShadowDepthBiasOf(spot: SpotLight, bias: Float64): Float64`
- 影の地図の行列（world → 光の clip 空間。縦横の比は 1）。GL と CPU が同じ物を使う。
  `pub def shadowMatrix(spot: SpotLight): Mat4.Mat4`
- `pub def effectiveMaxPointLights(cmd: Scene3dCmd): Int32`
- 描画時に自動適用。上限を超えた場合のみ、点光源は視野と画面中央への近さ、スポットはカメラからの距離で選ぶ。
  `pub def pickLights(cmd: Scene3dCmd): Scene3dCmd`
- 落とす光があれば、種類ごとに (鍵, 知らせる 1 行)。毎コマ通るので、呼ぶ側が鍵ごとに初回 1 回だけ出す（GL と CPU で同じ文面）。
  `pub def droppedLightsWarnings(cmd: Scene3dCmd): List[(String, String)]`
- 変種 v の字（"" = 既定・+ps・+pu・+psx・+sh・+ao の組。描き手のプログラムの鍵と同じ並び）。
  `pub def preloadVariantKey(v: PreloadVariant): String`

## Scene3d.BakedShadows — `engine/src/scene3d/Scene3d/BakedShadows.flix`
- path の JSON（ShadowmaskBake.bake が書いた物）と、その JSON と同じフォルダの絵（JSON の images の PNG）を読む。読み込み（ループの前）で 1 回呼ぶ。
  `pub def load(path: String): Option[Scene3d.BakedShadows] \ Fs.FileRead + IO + LoadProgress`

## Scene3d.PointShadows — `engine/src/scene3d/Scene3d/PointShadows.flix`
- 影を落とす点光源 1 本の材料。pointIndex = pickLights の後の点光源の並びの番号・slot = atlas の塊の番号（0 から）・
  `pub type alias ShadowedPointLight = { pointIndex = Int32, slot = Int32, position = Vec3.Vec3, range = Float64, near = Float64, far = Float64, strength = Float64, faces = Vector[Mat4.Mat4], frustums = Vector[Frustum.Frustum] }`
- 点光源の影の atlas 1 枚の材料。tileSize = 面 1 つの一辺の画素（縮めた後）・blocksPerRow = 塊（灯り 1 本の 6 面を 3 × 2 に並べた物）の横の数・
  `pub type alias Atlas = { tileSize = Int32, blocksPerRow = Int32, width = Int32, height = Int32, pcfRadius = Int32, bias = Float64, normalBias = Float64, guardScale = Float64, lights = List[ShadowedPointLight], requestedSize = Int32 }`
- 点光源の影の約束（GL・WebGPU・CPU で同じ）。scene は pickLights の後の場面。
  `pub def atlasOf(scene: Scene3d.Scene3dCmd): Option[Atlas]`
- 面 f（0〜5 = +X・−X・+Y・−Y・+Z・−Z）の前の向き F・上 U・右 R（R × U = F。Camera3d の right × up = forward と同じ向き）。
  `pub def basisOf(face: Int32): { right = Vec3.Vec3, up = Vec3.Vec3, forward = Vec3.Vec3 }`
- 面 f の world → 光の clip の行列 = perspective(s, s, near, far) × ofLinearRows(R, U, −F) × translate(−位置)（s = guard）。
  `pub def faceMatrixOf(position: Vec3.Vec3, near: Float64, far: Float64, guard: Float64, face: Int32): Mat4.Mat4`
- 面 f の world → 光の目の座標（GL の目の座標・−Z を見る）= ofLinearRows(R, U, −F) × translate(−位置)。
  `pub def faceViewOf(position: Vec3.Vec3, face: Int32): Mat4.Mat4`
- 面の射影 = perspective(s, s, near, far)（s = guard。6 面で同じ）。
  `pub def faceProjectionOf(near: Float64, far: Float64, guard: Float64): Mat4.Mat4`
- atlas の中の slot 番目の灯りの面 f の画素の原点 (x, y)（行 0 が ndc.y = −1 の側。GL の深度テクスチャと CPU の地図の数え方）。
  `pub def tileOriginOf(atlas: Atlas, slot: Int32, face: Int32): (Int32, Int32)`
- 面の目の奥行きを地図の値（ndc.z = A − B / 奥行き）へ写す A と B（A = (far + near) / (far − near)・B = 2 far near / (far − near)）。
  `pub def depthTermsOf(light: ShadowedPointLight): (Float64, Float64)`
- 点光源 light の影の地図に描くビルボード（castShadows が真で shadowCasterScale の成分が両方正・板の外の円が光の range の球に掛かる物。来た順）と、
  `pub def castingBillboardsOf(scene: Scene3d.Scene3dCmd, light: ShadowedPointLight): List[(Scene3d.BillboardFields, Vec3.Vec3)]`

## Scene3d.Psx — `engine/src/scene3d/Scene3d/Psx.flix`
- 色の 1 成分のビット数を 0（切る）か 1〜8 にそろえた物。
  `pub def colorDepthOf(look: Scene3d.PsxLook): Int32`
- 頂点を丸める格子（0 以下・NaN は 0 = 切る）。
  `pub def vertexSnapOf(look: Scene3d.PsxLook): Float64`
- アフィンの割合を 0..1 にそろえた物（NaN は 0）。
  `pub def affineOf(look: Scene3d.PsxLook): Float64`
- ディザの強さ（0 以下・NaN は 0）。
  `pub def ditherStrengthOf(look: Scene3d.PsxLook): Float64`
- PS1 風の手が 1 つでも効くか（偽なら描き手は今までと同じプログラムと同じ絵）。
  `pub def isOn(look: Scene3d.PsxLook): Bool`
- ディザの表の値（4×4 の格子の x・y。上の行が y = 0）。色の 1 段（2^(8 − ビット数) の 8 bit の段）を 1 とした量で、ditherStrength を掛ける前。
  `pub def ditherAt(pattern: Scene3d.DitherPattern, x: Int32, y: Int32): Float64`
- PS1 の GPU のディザの表（行優先 4×4・8 bit の値に足す量）。
  `pub def psxTable(): List[Int32]`
- ディザの表の番号（描き手の uniform・CPU の分岐で使う。Psx = 0・Bayer4x4 = 1・Off = 2）。
  `pub def patternCode(pattern: Scene3d.DitherPattern): Int32`
- 画面の値の色の 1 成分 c（0..1）を、ビット数 bits・ディザの量 d（ditherAt × 強さ。1 段 = 1）で丸めた値（3 つの描き手が同じ式を書く）:
  `pub def quantize(bits: Int32, d: Float64, c: Float64): Float64`

## Scene3d.StaticBatch — `engine/src/scene3d/Scene3d/StaticBatch.flix`
- つなぐ計画の 1 つ。Single = そのまま描く物・Combine = 1 つの形につなぐ物（2 つ以上・来た順）。
  `pub enum PlanEntry { case Single(Scene3d.Instance3d) case Combine(List[Scene3d.Instance3d]) }`
- 置いた物 1 つの鍵（keysWith）。shape = 形の中身の鍵（1 回しか使わないかを数える）・unit = つなぐ単位の鍵（つながない物は None）。
  `pub type alias ItemKeys = { shape = String, unit = Option[String] }`
- i をつないでよいか: lightmap・骨の重み・法線マップ・風の無い物で、影を落とす物（castShadows が真）で、画素の模様で透かしていない物（ditherOpacity が 1）。
  `pub def isCombinable(i: Scene3d.Instance3d): Bool`
- 繋ぎ方の旗（描き手が選ぶ）。vertexTints = 材質のある物を tint の違いを越えて繋ぐ（違う時は頂点ごとの線形の tint を形に持たせる。
  `pub type alias CombineMode = { vertexTints = Bool, sharedShapes = Bool }`
- mode で繋ぐ時の i の鍵。planFromKeysWith に同じ mode を渡す。
  `pub def keysWith(mode: CombineMode, i: Scene3d.Instance3d): ItemKeys`
- 入力順の items をつなぐ計画。鍵は内部で求める。
  `pub def planOf(items: List[Scene3d.Instance3d]): Vector[PlanEntry]`
- 計算済みの鍵を使う計画。keys は同じ mode で keysWith から求める。
  `pub def planFromKeysWith(mode: CombineMode, keys: Vector[ItemKeys], items: Vector[Scene3d.Instance3d]): Vector[PlanEntry]`
- 計画の 1 つの描く物（Combine はここでつなぐ）。
  `pub def instanceOf(e: PlanEntry): Scene3d.Instance3d`
- mode で繋ぐ時の計画の 1 つの描く物（instanceOf の旗を受ける形）。
  `pub def instanceWith(mode: CombineMode, e: PlanEntry): Scene3d.Instance3d`
- items をつないだ物（planOf の並びのまま instanceOf を当てる。1 回で全部作る形）。
  `pub def combineAll(items: List[Scene3d.Instance3d]): List[Scene3d.Instance3d]`
- mode で items をつないだ物（combineAll の旗を受ける形）。
  `pub def combineAllWith(mode: CombineMode, items: List[Scene3d.Instance3d]): List[Scene3d.Instance3d]`
- group（同じ単位の物・2 つ以上）を 1 つの形につないで置いた物。world は単位行列。
  `pub def combine(group: List[Scene3d.Instance3d]): Scene3d.Instance3d`
- mode で group をつないだ物（combine の旗を受ける形）。mode の vertexTints が真で、材質のある物の tint が単位の中で違う時は、
  `pub def combineWith(mode: CombineMode, group: List[Scene3d.Instance3d]): Scene3d.Instance3d`

## Scene3d.WaveGrid — `engine/src/scene3d/Scene3d/WaveGrid.flix`
- `pub type alias Grid = { name = String, origin = Vec2.Vec2, size = Vec2.Vec2, width = Float64 }`
- `pub def withGrid(g: Grid, spec: ShaderDoc.Spec): ShaderDoc.Spec`
- `pub def gridOf(spec: ShaderDoc.Spec): Option[Grid]`

## ScreenEffects3d — `engine/src/scene3d/ScreenEffects3d.flix`
- SSAO の値（Godot の Environment の ssao_*・Unity URP の SSAO と同じ物）。
  `pub type alias AmbientOcclusion = { radius = Float64, intensity = Float64, power = Float64, taps = Int32, thickness = Float64, scale = Float64, lightAffect = Float64, gtao = Bool }`
- 既定の SSAO（半径 1 m・強さ 2・曲線 1.5・12 点・2 m より離れた点は数えない・mask は半分の解像度・直接光には掛けない）。
  `pub def ambientOcclusion(): AmbientOcclusion`
- 場面の色の代わりに描き手が出す内側の絵（PostStack.DebugView の行き先）。AmbientOcclusion = SSAO の mask（灰色）。
  `pub enum ScreenDebug with Eq, ToString { case AmbientOcclusion }`
- taps を 4〜16 に丸めた数。
  `pub def tapsOf(ao: AmbientOcclusion): Int32`
- scale を 0.25〜1 に丸めた倍率（有限でない値は 1）。
  `pub def scaleOf(ao: AmbientOcclusion): Float64`
- power を 0.1 以上に丸めた曲線（0 以下の pow は値が決まらない）。
  `pub def powerOf(ao: AmbientOcclusion): Float64`
- lightAffect を 0..1 に丸めた割合。
  `pub def lightAffectOf(ao: AmbientOcclusion): Float64`
- 場面の描き先 width × height の画素に対する mask の大きさ（1 画素以上）。
  `pub def maskSizeOf(ao: AmbientOcclusion, width: Int32, height: Int32): (Int32, Int32)`

## ScreenEffects3d.ReflectionTrace — `engine/src/scene3d/ScreenEffects3d/ReflectionTrace.flix`
- 辿る歩数・歩き終えた後の二分の回数。
  `pub def ssrSteps(): Int32`
- `pub def ssrRefineSteps(): Int32`
- 線の始まりを自分の画素から離す長さ（画素）。自分の面に当たるのを防ぐ。
  `pub def ssrStartPixels(): Float64`
- 線の終わりの上限（始点の奥行きの何倍か）。画面の端に着く方が近ければそちらで終わる。
  `pub def ssrMaxReach(): Float64`
- 写しの面より奥へ入ってよい厚み（面までの距離に対する比率）。
  `pub def ssrThicknessRatio(): Float64`
- SSR と環境マップのブレンドを始める粗さ。
  `pub def ssrFadeRoughness(): Float64`
- 反射色の補間で同じ面とみなす距離差（距離に対する比率）。
  `pub def ssrDepthRatio(): Float64`
- 粗い面の映り込みがにじむ広がり（交点までの距離 1 あたりの半径）を、粗さの 2 乗から決める倍率。
  `pub def ssrSpreadScale(): Float64`
- 幅 width・高さ height の写しの、ぼかした mipの一番小さい段（段 0 = 写しそのもの。短い辺が 8 画素を切る手前・多くて 6）。
  `pub def ssrBlurTopLevel(width: Int32, height: Int32): Int32`
- この roughness を超える画素は辿らない。
  `pub def ssrMaxRoughness(): Float64`
- 画面の端のこの割合で確からしさを 0 へ絞る・目の方へ戻る線の絞り（反射の向きの奥行き成分がこの値で 1）。
  `pub def ssrEdgeFade(): Float64`
- `pub def ssrAwayFade(): Float64`

## ShaderAst — `engine/src/shader/ShaderAst.flix`
- 値の型（printer が宣言の型の字を選ぶ）。Texture2d は色の絵・DepthTexture2d は奥行きの絵（GLSL はどちらも sampler2D）・
  `pub enum Ty with Eq, ToString { case F32, I32, U32, Bool, Vec2, Vec3, Vec4, IVec2, IVec4, Mat3, Mat4, Texture2d, DepthTexture2d, DepthTexture2dMs, DepthTexture2dArray, Sampler, Void }`
- 式の型のマーカー（Expr[t] の t）。値は持たない。
  `pub enum Float { case Float }`
- `pub enum Int { case Int }`
- `pub enum UInt { case UInt }`
- `pub enum Boolean { case Boolean }`
- `pub enum Vec2 { case Vec2 }`
- `pub enum Vec3 { case Vec3 }`
- `pub enum Vec4 { case Vec4 }`
- `pub enum IVec2 { case IVec2 }`
- `pub enum Mat3 { case Mat3 }`
- `pub enum Mat4 { case Mat4 }`
- `pub enum Tex { case Tex }`
- `pub enum DepthTex { case DepthTex }`
- `pub enum DepthTexMs { case DepthTexMs }`
- 出す言語。
  `pub enum Lang with Eq { case Glsl, Wgsl }`
- 二項の演算。
  `pub enum BinOp with Eq { case Add, Sub, Mul, Div, Mod, Lt, Le, Gt, Ge, EqOp, Ne, And, Or, BitAnd, Shl }`
- 組み込みの関数（名前は言語ごとに printer が選ぶ）。
  `pub enum BuiltinFn with Eq { case Floor, Abs, Normalize, Asin, Sign, Fwidth, Length, Dot, Distance, Cross, Atan2, Max, Min, Determinant, Clamp, Mix case TextureSize case TargetDepthTexel case TargetTexel case TargetDepthTexelMs case TargetColorTexel case Fract, Sqrt, Pow, Cos, Sin }`
- uniform の読み方の字（base に swizzle を付けて読む。swizzle は空でよい）。
  `pub type alias Access = { base = String, swizzle = String }`
- uniform の読み: name = 名前（鍵）・ty = 型・言語ごとの読む字（None はその言語では宣言しない欄）・
  `pub type alias UniformRef = { name = String, ty = Ty, glsl = Option[Access], wgsl = Option[Access], glslType = String, length = Option[Int32] }`
- 文の置き方: Inline = 1 行（GLSL は波かっこを付けない）・Block = 波かっこのブロック。
  `pub enum Layout with Eq { case Inline, Block }`
- print する時に初めて作る字（光の式の木の生成のように重い字）と、その字が読む定義（deps）と uniform。
  `pub type alias GeneratedText = { text = String, deps = List[Definition], uniforms = List[UniformRef] }`
- 言語ごとの本文の字（extern 関数）。Text = この字を置く・Outside = 周りの字が定義する（置かない）・Missing = この言語には無い（print すると止める）。
  `pub enum Body { case Text(String) case Generated(String, Lazy[GeneratedText]) case Outside case Missing }`
- `pub def eq(a1: Body, b1: Body): Bool`
- 生成した字 text の GeneratedText。deps = candidates のうち名前が字に名前として出てくる物・uniforms = uniforms のうち GLSL の名前が字に出てくる物。
  `pub def generatedText(text: String, candidates: List[Definition], uniforms: List[UniformRef]): GeneratedText`
- extern 関数: 本文は言語ごとの字。deps = 本文が読む定義（先に並べる。Generated の本文が読む物は本文が持つ）・
  `pub type alias ExternDef = { name = String, ret = Ty, params = List[Ty], glsl = Body, wgsl = Body, deps = List[Def], derivative = Bool }`
- 決まった値の配列（GLSL は大域の const・WGSL は使う関数の頭の var）。
  `pub type alias ConstArrayDef = { name = String, elem = Ty, values = List[String] }`
- `pub type alias Expr[t] = ExprData[t]`
- 文（外から case を作らせない）。
  `pub type alias Statement = Stmt`
- 定義（外から case を作らせない）。
  `pub type alias Definition = Def`
- 式の型。
  `pub def tyOf(e: Expr[t]): Ty`
- 定義の名前。
  `pub def nameOf(d: Definition): String`
- 型のマーカー t の値の型（引数・局所の変数を作る時に、マーカーの値 Float.Float・Vec3.Vec3 などを渡す）。
  `pub type alias TyWitness[t] = t`
- `pub def tyOfMarker(x: t): Ty } instance Marker[Float] { pub def tyOfMarker(_x: Float): Ty`
- float のリテラル（字のまま出す。1e-12 などの綴りを保つため字で受ける）。小数点か指数の無い字は止める（WGSL が i32 と読む）。
  `pub def f(text: String): Expr[Float]`
- 整数のリテラル。
  `pub def i(x1: Int32): Expr[Int]`
- 真偽のリテラル。
  `pub def bool(b1: Bool): Expr[Boolean]`
- 名前の読み（引数・局所の変数）。
  `pub def ref(w1: TyWitness[t], name: String): Expr[t] with Marker[t]`
- uniform の読み。u#ty はマーカー t と同じ型にする。
  `pub def uniform(w1: TyWitness[t], u: UniformRef): Expr[t] with Marker[t]`
- 描き先の左上を 0 とする画素の位置。targetRect = 描き先の矩形 (左下の x, y, 幅, 高さ) の uniform（GLSL の gl_FragCoord は描き先の左下が原点なので、この矩形で直す。WGSL では読まない）。
  `pub def pixelFromTopLeft(targetRect: UniformRef): Expr[IVec2]`
- 描き先の画素の真ん中の NDC（−1..1・y は上へ）。targetRect = 描き先の矩形 (左下の x, y, 幅, 高さ) の uniform（GLSL の gl_FragCoord は描き先の左下が原点なので、この矩形で直す。WGSL では読まない）・width と height = 描き先の大きさ（画素）。
  `pub def pixelNdc(targetRect: UniformRef, width: Expr[Float], height: Expr[Float]): Expr[Vec2]`
- 描き先いっぱいを覆う三角形の頂点の clip の位置（vertex の入口で使う）。
  `pub def fullscreenPosition(): Expr[Vec4]`
- 四角の角（0〜1・y は下向き）。
  `pub def quadCorner(): Expr[Vec2]`
- frag が表の面か（入口の本文の中だけで読む。GLSL は gl_FrontFacing・WGSL は入口の @builtin(front_facing)）。
  `pub def frontFacing(): Expr[Boolean]`
- 言語ごとに字の違う式（材質の部品が作った字・言語ごとに引数の違う絵の読み）。字が 1 つの名前・欄の読み・呼び出しでなければ printer が括弧で包む。
  `pub def rawExpr(w1: TyWitness[t], glsl: String, wgsl: String, deps: List[Definition], derivative: Bool): Expr[t] with Marker[t]`
- 言語 lang だけの字の式（片方の言語の字しか持たない部品。GL の描き手は GLSL の材質の部品だけを持つ）。ほかの言語で print すると止める。
  `pub def rawExprIn(w1: TyWitness[t], lang: Lang, text: String, deps: List[Definition], derivative: Bool): Expr[t] with Marker[t]`
- 言語ごとに名前か引数の並びの違う関数の呼び出し（GLSL は glslName(glslArgs)・WGSL は wgslName(wgslArgs)）。deps と derivative は rawExpr と同じ。
  `pub def callIn(w1: TyWitness[t], glslName: String, glslArgs: List[Arg], wgslName: String, wgslArgs: List[Arg], deps: List[Definition], derivative: Bool): Expr[t] with Marker[t]`
- WGSL の sampler の名前 name の引数（callIn の WGSL の引数）。
  `pub def samplerArg(name: String): Arg`
- 同じ型どうしの四則。
  `pub def add(a1: Expr[t], b1: Expr[t]): Expr[t] with Numeric[t]`
- `pub def sub(a1: Expr[t], b1: Expr[t]): Expr[t] with Numeric[t]`
- `pub def mul(a1: Expr[t], b1: Expr[t]): Expr[t] with Numeric[t]`
- `pub def div(a1: Expr[t], b1: Expr[t]): Expr[t] with Numeric[t]`
- float のベクトルと f32 の四則（a1 の型のまま）。
  `pub def addS(a1: Expr[t], s: Expr[Float]): Expr[t] with FloatLike[t]`
- `pub def mulS(a1: Expr[t], s: Expr[Float]): Expr[t] with FloatLike[t]`
- `pub def divS(a1: Expr[t], s: Expr[Float]): Expr[t] with FloatLike[t]`
- 行列 × ベクトル・行列 × 行列。
  `pub def mulMV(m: Expr[Mat4], v: Expr[Vec4]): Expr[Vec4]`
- `pub def mulMM(a1: Expr[Mat4], b1: Expr[Mat4]): Expr[Mat4]`
- ビットの積。
  `pub def bitAnd(a1: Expr[Int], b1: Expr[Int]): Expr[Int]`
- スカラーの比べ。
  `pub def lt(a1: Expr[t], b1: Expr[t]): Expr[Boolean] with Scalar[t]`
- `pub def le(a1: Expr[t], b1: Expr[t]): Expr[Boolean] with Scalar[t]`
- `pub def gt(a1: Expr[t], b1: Expr[t]): Expr[Boolean] with Scalar[t]`
- `pub def ge(a1: Expr[t], b1: Expr[t]): Expr[Boolean] with Scalar[t]`
- `pub def eq(a1: Expr[t], b1: Expr[t]): Expr[Boolean] with Scalar[t]`
- `pub def ne(a1: Expr[t], b1: Expr[t]): Expr[Boolean] with Scalar[t]`
- 論理の積・和。
  `pub def and_(a1: Expr[Boolean], b1: Expr[Boolean]): Expr[Boolean]`
- `pub def or_(a1: Expr[Boolean], b1: Expr[Boolean]): Expr[Boolean]`
- 符号を返す。
  `pub def neg(a1: Expr[t]): Expr[t] with Numeric[t]`
- 意味の無い括弧（今の字の括弧を保つ）。
  `pub def paren(a1: Expr[t]): Expr[t]`
- cond ? a1 : b1。a1 と b1 は両方を計算してよい式だけ（WGSL の select は両側を計算する。危ない側は If の文で書く）。
  `pub def ternary(cond: Expr[Boolean], a1: Expr[t], b1: Expr[t]): Expr[t]`
- 決まった値の配列 array の index 番目（配列の要素は f32）。
  `pub def at(array: Definition, index: Expr[Int]): Expr[Float]`
- 大域の変数 d の値（配列でない物）。
  `pub def readGlobal(w1: TyWitness[t], d: Definition): Expr[t] with Marker[t]`
- 大域の配列の変数 d の index 番目。
  `pub def readGlobalAt(w1: TyWitness[t], d: Definition, index: Expr[Int]): Expr[t] with Marker[t]`
- `pub def x(v: Expr[t]): Expr[Swizzle.Elem[t]] with Swizzle[t]`
- `pub def y(v: Expr[t]): Expr[Swizzle.Elem[t]] with Swizzle[t]`
- `pub def z(v: Expr[t]): Expr[Float] with Has3[t]`
- `pub def w(v: Expr[Vec4]): Expr[Float]`
- `pub def r(v: Expr[t]): Expr[Float] with FloatVector[t]`
- `pub def g(v: Expr[t]): Expr[Float] with FloatVector[t]`
- `pub def b(v: Expr[t]): Expr[Float] with Has3[t]`
- `pub def a(v: Expr[Vec4]): Expr[Float]`
- `pub def xy(v: Expr[t]): Expr[Vec2] with Has3[t]`
- `pub def xz(v: Expr[t]): Expr[Vec2] with Has3[t]`
- `pub def zw(v: Expr[Vec4]): Expr[Vec2]`
- `pub def xyz(v: Expr[Vec4]): Expr[Vec3]`
- `pub def rgb(v: Expr[Vec4]): Expr[Vec3]`
- `pub def vec2Of(x1: Expr[Float], y1: Expr[Float]): Expr[Vec2]`
- `pub def vec3Of(x1: Expr[Float], y1: Expr[Float], z1: Expr[Float]): Expr[Vec3]`
- `pub def vec3Splat(x1: Expr[Float]): Expr[Vec3]`
- `pub def vec4Of(x1: Expr[Float], y1: Expr[Float], z1: Expr[Float], w1: Expr[Float]): Expr[Vec4]`
- `pub def vec3FromVec2(v: Expr[Vec2], z1: Expr[Float]): Expr[Vec3]`
- `pub def vec4FromVec3(v: Expr[Vec3], w1: Expr[Float]): Expr[Vec4]`
- `pub def ivec2Of(x1: Expr[Int], y1: Expr[Int]): Expr[IVec2]`
- `pub def ivec2Splat(x1: Expr[Int]): Expr[IVec2]`
- `pub def ivec2FromVec2(v: Expr[Vec2]): Expr[IVec2]`
- `pub def vec2FromIVec2(v: Expr[IVec2]): Expr[Vec2]`
- `pub def toFloat(x1: Expr[Int]): Expr[Float]`
- `pub def toInt(x1: Expr[Float]): Expr[Int]`
- `pub def floor(a1: Expr[t]): Expr[t] with FloatLike[t]`
- `pub def abs(a1: Expr[t]): Expr[t] with FloatLike[t]`
- `pub def normalize(a1: Expr[t]): Expr[t] with FloatVector[t]`
- `pub def asin(a1: Expr[Float]): Expr[Float]`
- `pub def fwidth(a1: Expr[t]): Expr[t] with FloatLike[t]`
- `pub def length(a1: Expr[t]): Expr[Float] with FloatVector[t]`
- `pub def dot(a1: Expr[t], b1: Expr[t]): Expr[Float] with FloatVector[t]`
- `pub def distance(a1: Expr[t], b1: Expr[t]): Expr[Float] with FloatVector[t]`
- `pub def cross(a1: Expr[Vec3], b1: Expr[Vec3]): Expr[Vec3]`
- `pub def atan2(y1: Expr[Float], x1: Expr[Float]): Expr[Float]`
- `pub def max(a1: Expr[t], b1: Expr[t]): Expr[t] with FloatLike[t]`
- 2 つの小さい方。
  `pub def minOf(a1: Expr[t], b1: Expr[t]): Expr[t] with FloatLike[t]`
- clamp(a1, lo, hi)（同じ型）。
  `pub def clamp(a1: Expr[t], lo: Expr[t], hi: Expr[t]): Expr[t] with FloatLike[t]`
- clamp(float のベクトル, f32, f32)（WGSL の printer が f32 をベクトルに広げる）。
  `pub def clampS(a1: Expr[t], lo: Expr[Float], hi: Expr[Float]): Expr[t] with FloatLike[t]`
- clamp(ivec2, ivec2, ivec2)。
  `pub def clampI(a1: Expr[IVec2], lo: Expr[IVec2], hi: Expr[IVec2]): Expr[IVec2]`
- 奥行きの絵 map の mip レベル 0 の大きさ（画素）。
  `pub def textureSize(map: Expr[DepthTex]): Expr[IVec2]`
- 色の絵 map の mip レベル 0 の大きさ（画素）。
  `pub def textureSizeOf(map: Expr[Tex]): Expr[IVec2]`
- GPU が描いた色の描き先 map の画素 texel（GL の行の数え方）の赤。
  `pub def targetTexel(map: Expr[Tex], texel: Expr[IVec2]): Expr[Float]`
- 小数の部分（x − floor(x)）。
  `pub def fract(a1: Expr[Float]): Expr[Float]`
- 平方根。
  `pub def sqrt(a1: Expr[Float]): Expr[Float]`
- a1 の a2 乗（a1 は 0 以上）。
  `pub def pow(a1: Expr[Float], a2: Expr[Float]): Expr[Float]`
- cos（ラジアン）。
  `pub def cos(a1: Expr[Float]): Expr[Float]`
- sin（ラジアン）。
  `pub def sin(a1: Expr[Float]): Expr[Float]`
- 整数のベクトル v の各成分に整数 s を掛ける。
  `pub def mulIS(v: Expr[IVec2], s: Expr[Int]): Expr[IVec2]`
- GPU が描いた奥行きの描き先 map の画素 texel の奥行き（行は GL の数え方。WGSL で描いた地図は行 0 が上なので、WGSL の字は読む直前に行を返す）。
  `pub def targetDepthTexel(map: Expr[DepthTex], texel: Expr[IVec2]): Expr[Float]`
- 標本つきの奥行きの描き先 map の標本 0 の、画素 texel の奥行き（行は GL の数え方）。
  `pub def targetDepthTexelMs(map: Expr[DepthTexMs], texel: Expr[IVec2]): Expr[Float]`
- 色の描き先 map（RGBA16Float など）の画素 texel の色（行は GL の数え方）。
  `pub def targetColorTexel(map: Expr[Tex], texel: Expr[IVec2]): Expr[Vec4]`
- mix(a1, b1, f32)。
  `pub def mixS(a1: Expr[t], b1: Expr[t], s: Expr[Float]): Expr[t] with FloatLike[t]`
- 変えない局所の値（GLSL は型つきの宣言・WGSL は let）。返り値の式でその名前を読む。
  `pub def let_(name: String, e: Expr[t]): (Statement, Expr[t])`
- 後で書き替える局所の変数（WGSL は var）。
  `pub def var_(name: String, e: Expr[t]): (Statement, Expr[t])`
- 代入（target は var_ の変数か大域の変数。違えば組む時に止める）。
  `pub def assign(target: Expr[t], e: Expr[t]): Statement`
- 1 足す（x++）。
  `pub def incr(target: Expr[Int]): Statement`
- 1 行の if（GLSL は波かっこなし。emitAndReturn のように 1 行に収まらない文はブロックに置く）。
  `pub def ifInline(cond: Expr[Boolean], s: Statement): Statement`
- ブロックの if。
  `pub def ifBlock(cond: Expr[Boolean], body: List[Statement]): Statement`
- ブロックの if と else。
  `pub def ifElse(cond: Expr[Boolean], body: List[Statement], otherwise: List[Statement]): Statement`
- for (int name = start; cond; name++)。body は数え上げの変数を受けて文を返す。layout は 1 行かブロックか。
  `pub def for_(name: String, start: Expr[Int], cond: Expr[Int] -> Expr[Boolean], layout: Layout, body: Expr[Int] -> List[Statement]): Statement`
- 値を返す。
  `pub def ret(e: Expr[t]): Statement`
- 画素を捨てる。
  `pub def discard_(): Statement`
- frag の色を出す（GLSL は fragColor への代入・WGSL は return）。入口の本文の最後の文にだけ置ける（if・for の中には置けない）。
  `pub def emit(e: Expr[Vec4]): Statement`
- frag の色を出して抜ける（GLSL は fragColor への代入と return・WGSL は return）。入口の本文の中だけに置ける。
  `pub def emitAndReturn(e: Expr[Vec4]): Statement`
- 言語ごとに頭の字の違う 1 行の文（頭の字 + 式 + ;。GLSL の大域の変数への代入と WGSL の局所の値のように、置き場だけが言語で違う所）。
  `pub def headed(glslHead: String, wgslHead: String, e: Expr[t]): Statement`
- 言語ごとに字の違う文（字下げと改行は printer が付ける。複数の行は改行で区切る。空の字はその言語では何も置かない）。
  `pub def rawStatement(glsl: String, wgsl: String): Statement`
- varying の補間: Smooth = 遠近で補正・Flat = 1 つの頂点の値・Affine = 画面の上でまっすぐ（PS1 風の uv）。
  `pub enum Interp with Eq { case Smooth, Flat, Affine }`
- varying 1 つ（location は WGSL の @location。GLSL は名前でつなぐ）。
  `pub type alias Varying = { name = String, ty = Ty, location = Int32, interp = Interp }`
- frag の入口: inputName = WGSL の入口の引数の struct の名前・declarations = 本文から辿れない定義（材質の部品・WGSL の binding の宣言）・
  `pub type alias FragmentEntry = { inputName = String, declarations = List[Definition], inputs = List[Varying], body = List[Statement], writesColor = Bool }`
- 頂点の属性 1 つ。glslLocation = GLSL の `layout (location = n) in`・wgslLocation = WGSL の入口の struct の @location（None はその言語では属性で受けない。
  `pub type alias Attribute = { name = String, ty = Ty, glslLocation = Option[Int32], wgslLocation = Option[Int32] }`
- vertex の入口: inputName・outputName = WGSL の入口の引数と返り値の struct の名前・declarations = 本文から辿れない定義（WGSL の binding の宣言）・
  `pub type alias VertexEntry = { inputName = String, outputName = String, declarations = List[Definition], attributes = List[Attribute], outputs = List[Varying], body = List[Statement] }`
- varying v の読み（frag の入口の本文の中だけ。GLSL は名前・Affine は w で割り戻す・WGSL は入口の引数の欄）。
  `pub def varying(w1: TyWitness[t], v: Varying): Expr[t] with Marker[t]`
- varying v を同じ名前の局所の値に置く文（言語ごとの字の部品が varying を名前で読む所。GLSL は in の名前のまま読めるので何も置かない・WGSL は入口の引数の欄を写す）。
  `pub def varyingAsLocal(v: Varying): Statement`
- 頂点の属性 a の読み（vertex の入口の本文の中だけ。GLSL は名前・WGSL は入口の引数の欄）。
  `pub def attribute(w1: TyWitness[t], a: Attribute): Expr[t] with Marker[t]`
- varying v に値 e を書く文（vertex の入口の本文の中だけ）。
  `pub def output(v: Varying, e: Expr[t]): Statement`
- clip の位置 e（GL の clip: z は −w..w）を出す文（vertex の入口の本文のif・for の外に 1 回だけ）。WGSL は sg_clipFromGl で z を 0..w へ移す。
  `pub def clipOut(e: Expr[Vec4]): Statement`
- 言語 lang でだけ置く文の並び（入口の本文の中だけ。ほかの言語では何も置かない）。
  `pub def onlyIn(lang: Lang, body: List[Statement]): Statement`
- GLSL の四角の角の属性 aCorner の location（GL の描き手の四角の buffer）。
  `pub def quadCornerLocation(): Int32`
- vertex v と frag f の組の誤り（f が受ける varying が v の表に同じ型・location・補間で無い・どちらかの表で location が重なる）。
  `pub def linkErrors(v: VertexEntry, f: FragmentEntry): List[String]`
- 関数の引数（名前と型）。返り値の式で本文から読む。
  `pub def param(w1: TyWitness[t], name: String): ((String, Ty), Expr[t]) with Marker[t]`
- 関数の定義。ret = 返り値の型（Void なら値を返さない）。
  `pub def function(name: String, ret: Ty, params: List[(String, Ty)], body: List[Statement]): Definition`
- extern 関数の定義。
  `pub def externFunction(x1: ExternDef): Definition`
- 決まった値の配列の定義。
  `pub def constArray(c: ConstArrayDef): Definition`
- 大域の変数の定義（name・型・配列の長さ・初めの値・片方の言語だけに置くならその言語）。
  `pub def privateVar(name: String, w1: TyWitness[t], length: Option[Int32], init: Option[Expr[t]], lang: Option[Lang]): Definition with Marker[t]`
- `pub type alias Arg = ArgData`
- 引数 1 つ。
  `pub def arg(e: Expr[t]): Arg`
- 関数 d を args で呼ぶ。w1 = 返り値の型のマーカー（d の返り値の型と同じにする）。引数の型が d の引数と違えば止める。
  `pub def call(w1: TyWitness[t], d: Definition, args: List[Arg]): Expr[t] with Marker[t]`
- 返り値の無い関数 d を呼ぶ文。
  `pub def callStmt(d: Definition, args: List[Arg]): Statement`
- frag の画素の位置（WGSL の入口が @builtin(position) を写す。GLSL は gl_FragCoord を直に読むので置かない）。
  `pub def fragCoord(): Definition`
- vertex の頂点の番号（WGSL の入口が @builtin(vertex_index) を写す。GLSL は gl_VertexID を直に読む）。
  `pub def vertexIndex(): Definition`
- roots と、それが言語 lang で辿って使う定義を、使う前に 1 回ずつ並べた列（roots の順を保つ）。
  `pub def collect(lang: Lang, roots: List[Definition]): Result[String, List[Definition]]`
- collect の Err で止める版。
  `pub def collectOrBug(lang: Lang, roots: List[Definition]): List[Definition]`
- 定義 d の、組む時の検査の誤りの文（関数でなければ空）。print は誤りがあれば止める。
  `pub def errorsOf(d: Definition): List[String]`

## ShaderAst.Entry — `engine/src/shader/ShaderAst/Entry.flix`
- frag の入口 e の定義と本文（entryOrBug）。
  `pub def fragmentOrBug(lang: Lang, e: FragmentEntry): (List[Definition], List[Statement])`
- vertex の入口 e の定義と本文（entryOrBug。WGSL は sg_clipFromGl を足す）。
  `pub def vertexOrBug(lang: Lang, e: VertexEntry): (List[Definition], List[Statement])`
- 入口が辿る定義 defs が画素の位置（r3d_fragCoord）を読むか。
  `pub def readsFragCoord(defs: List[Definition]): Bool`
- 入口が辿る定義 defs が頂点の番号（r3d_vertexIndex）を読むか。
  `pub def readsVertexIndex(defs: List[Definition]): Bool`
- 入口の本文 body か、それが辿る関数 defs が四角の角（quadCorner）を読むか。
  `pub def readsQuadCorner(defs: List[Definition], body: List[Statement]): Bool`
- 入口の本文が表裏（frontFacing）を読むか（入口が辿る関数の中では使えないので本文だけを見る）。
  `pub def readsFrontFacing(body: List[Statement]): Bool`

## ShaderAst.Glsl — `engine/src/shader/ShaderAst/Glsl.flix`
- 型の字。
  `pub def tyName(t: Ty): String`
- 式の字。
  `pub def expression(e: Expr[t]): String`
- 定義 1 つの字（辿った定義は含めない）。
  `pub def definition(d: Definition): String`
- roots と、それが辿って使う定義を、使う前に 1 回ずつ並べた字（読む uniform の宣言の行が先。組む時の検査を通す）。
  `pub def print(roots: List[Definition]): String`
- uniform refs の宣言の行（並べた順。GLSL の名前の重なりは 1 行に）。
  `pub def uniformDeclarations(refs: List[ShaderAst.UniformRef]): String`
- frag の入口の字（#version・in の宣言・fragColor・uniform の宣言・辿った定義・main）。
  `pub def fragment(e: ShaderAst.FragmentEntry): String`
- vertex の入口の字（#version・属性・out の宣言・uniform の宣言・辿った定義・main）。四角の角を読む本文は aCorner の属性を先に置く。
  `pub def vertex(e: ShaderAst.VertexEntry): String`

## ShaderAst.Wgsl — `engine/src/shader/ShaderAst/Wgsl.flix`
- 型の字。
  `pub def tyName(t: Ty): String`
- 式の字。
  `pub def expression(e: Expr[t]): String`
- 定義 1 つの字（辿った定義は含めない）。
  `pub def definition(d: Definition): String`
- roots と、それが辿って使う定義を、使う前に 1 回ずつ並べた字（組む時の検査を通す）。
  `pub def print(roots: List[Definition]): String`
- frag の入口の字（辿った定義・入口の引数の struct・fs_main）。画素の位置を読む本文は入口の頭で r3d_fragCoord へ写す。
  `pub def fragment(e: ShaderAst.FragmentEntry): String`
- vertex の入口の字（辿った定義・入口の引数と返り値の struct・vs_main）。頂点の番号を読む本文は入口の頭で r3d_vertexIndex へ写す。
  `pub def vertex(e: ShaderAst.VertexEntry): String`

## ShaderDoc — `engine/src/shader/ShaderDoc.flix`
- 位置 (u,v) のどちらの軸を読むか。
  `pub enum Axis with Eq, ToString { case U case V }`
- 3D の world の軸（左手系。X = 東・Y = 上・Z = 北。Scene3d と同じ約束）。World / Normal の成分。
  `pub enum Axis3 with Eq, ToString { case X case Y case Z }`
- Worley（セルノイズ）の出力の選び方。F2mF1 が網目（水面の目地）。
  `pub enum WorleyOut with Eq, ToString { case F1 case F2 case F2mF1 }`
- Tex がテクスチャのどのチャンネルを読むか。既定は R（明るさ・マスクの慣習）。
  `pub enum TexChan with Eq, ToString { case R case G case B case A }`
- tex / blur がテクスチャを読むときの補間（wgpu の FilterMode・Unity の Point/Linear と同じ 2 択）。
  `pub enum FilterMode with Eq, ToString { case Nearest case Linear }`
- 2 つの場を合わせる素の計算。混ぜる意図（0..1 の重み）は Blend を使い、これは生の値の合成。
  `pub enum BinOp with Eq, ToString { case Add case Sub case Mul case Min case Max case Step case PowPositive case Div }`
- 1 つの場に掛ける素の関数。
  `pub enum UnOp with Eq, ToString { case Neg case Abs case Fract case Floor case Sin case Cos case Sat case OneMinus case Sqrt case Fwidth case Log2 }`
- 値の場（スカラー・0..1 目安）。GPU では 1 個の float、CPU では Float64 になる。
  `pub enum Field { case Const(Float64) case Uv({ axis = Axis }) case Worley({ scale = Float64, seed = Int32, out = WorleyOut }) case Fbm({ octaves = Int32, scale = Float64, seed = Int32 }) case FbmTile({ octaves = Int32, scale = Float64, period = Vec2.Vec2, seed = Int32 }) case Smoothstep({ lo = Float64, hi = Float64, of = Field }) case Scaled({ factor = Float64, scroll = Vec2.Vec2, of = Field }) case Warp({ amount = Float64, scale = Float64, seed = Int32, of = Field }) case Mix({ a = Field, b = Field, t = Float64 }) case Blend({ a = Field, b = Field, by = Field }) case Disk({ cx = Float64, cy = Float64, radius = Float64, feather = Float64 }) case Radial({ cx = Float64, cy = Float64 }) case RadialAspect({ cx = Float64, cy = Float64, aspect = Float64 }) case Quantize({ of = Field, steps = Int32 }) case Scales({ scale = Float64, stagger = Float64 }) case Glints({ scale = Float64, rate = Float64, density = Float64, seed = Int32 }) case Ripples({ freq = Float64, amp = Float64, speed = Float64, seed = Int32 }) case Sparkle({ scale = Float64, rate = Float64, density = Float64, seed = Int32 }) case Bin({ op = BinOp, a = Field, b = Field }) case Hash1({ scale = Float64, seed = Int32, bucket = Option[Field] }) case Hash2({ scale = Float64, seed = Int32, comp = Axis, bucket = Option[Field] }) case Un({ op = UnOp, of = Field }) case Pow({ of = Field, p = Float64 }) case Time({ scale = Float64, offset = Field }) case Tiling({ tiles = Vec2.Vec2, of = Field }) case Snap({ cells = Vec2.Vec2, of = Field }) case Swirl({ cx = Float64, cy = Float64, strength = Float64, rate = Float64, of = Field }) case Angle({ cx = Float64, cy = Float64 }) case Rotate({ cx = Float64, cy = Float64, turns = Float64, rate = Float64, of = Field }) case Ref(String) case Tex({ name = String, chan = TexChan }) case Shift({ dx = Field, dy = Field, of = Field }) case TexBlur({ name = String, chan = TexChan, radius = Vec2.Vec2, taps = Int32, amount = Field }) case TexSize({ name = String, axis = Axis }) case RectSize({ axis = Axis }) case Sampler({ filter = FilterMode, of = Field }) case Param({ name = String }) case World({ axis = Axis3 }) case PositionOffset({ axis = Axis3 }) case Normal({ axis = Axis3 }) case VertexColor({ chan = TexChan }) case SceneColor({ chan = TexChan, refraction = Float64, dx = Field, dy = Field }) case SceneDepthDifference({ vertical = Bool }) case At({ u = Field, v = Field, of = Field }) case Triplanar({ scale = Float64, sharpness = Float64, of = Field }) }`
- 面の色（rgb）。
  `pub enum Shade { case Solid(Color) case Ramp({ lo = Color, hi = Color, field = Field }) case Gradient({ stops = List[(Float64, Color)], field = Field }) case Cosine({ a = Color, b = Color, c = Color, d = Color, field = Field }) case Rgb({ r = Field, g = Field, b = Field }) }`
- 面の出力（このピクセルの最終色とアルファ）。
  `pub enum Out { case Fill({ shade = Shade, alpha = Field }) }`
- シェーダー面 1 枚ぶんの宣言（theme.json の materials[i].surface に対応する予定）。
  `pub type alias Spec = { name = String, cycleRate = Float64, bindings = List[(String, Field)], out = Out }`
- 動作確認用の最小 Spec: 時間で lo↔hi を行き来する横グラデ（Uv U + 位相回し）。
  `pub def demoSurface(): Spec`
- 水のリアル版: Worley F2−F1 の網目（目地）を、ドメインワープでうねらせ、
  `pub def waterVeins(): Spec`
- マグマの正典 Spec（水と同じ骨格を熱いパレットで組み替えた対の素材）。
  `pub def lavaVeins(): Spec`
- この Spec を塗ったときの「代表色」（F8 注釈・SoftRaster など GLSL を走らせられない
  `pub def representativeColor(spec: Spec): Color`
- 場の木を前置順（親 → 子）で 1 本ずつ f に渡して畳み込む汎用の走査。
  `pub def foldField(f: (a, Field) -> a, acc: a, field: Field): a`
- foldField の、各節に「その節の tex / blur の補間」（Sampler の内側なら その filter）も渡す形。
  `pub def foldFieldScoped(f: (a, FilterMode, Field) -> a, filter: FilterMode, acc: a, field: Field): a`
- Spec の tex / blur が読むテクスチャ名を f で書き換える（形は変えない）。
  `pub def renameTex(f: String -> String, spec: Spec): Spec`
- Spec の場を「bindings（前から）→ 色 → alpha」の順に並べる。texNames と、場を全部見る走査はこの並びを使う。
  `pub def fieldsOf(spec: Spec): List[Field]`
- Spec が読むテクスチャ名を texReads の並びから重複なしで列挙する（寸法だけを引く TexSize の名前も入る）。
  `pub def texNames(spec: Spec): List[String]`
- Spec が読む (テクスチャ名, 補間) の組を「bindings（前から）→ 色 → alpha」の初出順・重複なしで列挙する。
  `pub def texReads(spec: Spec): List[(String, FilterMode)]`
- Spec が読む Param の名前を「bindings（前から）→ 色 → alpha」の初出順・重複なしで列挙する。
  `pub def paramNames(spec: Spec): List[String]`
- Param の名前に使える字か（英数字と '_'・1 字以上）。JSON の読みが確かめる。
  `pub def paramNameOk(name: String): Bool`
- Spec の Param を、値の表の値の Const に置き換える（表に無い名前は 0）。
  `pub def bindParams(params: Map[String, Float64], spec: Spec): Spec`
- この節が、子の場を自分の uv と違う uv で読むなら、その子（shift の dx・dy は今の uv で読むので入らない）。
  `pub def remappedChild(field: Field): Option[Field]`
- 負の指数の pow の底の下限（GLSL と CPU が同じ値を読む）。
  `pub def negPowFloor(): Float64`
- 2 を底にした対数（UnOp.Log2）の下限（2^-40。0 と負の数をこの値として扱い、GLSL と CPU で同じ値にする）。
  `pub def log2Floor(): Float64`
- 負の指数の pow の答えの上限。
  `pub def negPowCeil(): Float64`
- taps を 1..64 に丸める（GLSL のループの上限と CPU の評価で同じ数を読む）。
  `pub def blurTaps(taps: Int32): Int32`
- Spec がぼかし（TexBlur）を使うか（GLSL の sg_blur を宣言するか）。
  `pub def usesBlur(spec: Spec): Bool`
- 指数が Param などの動く場のときだけ補助関数が要る。定数の Field.Pow は従来のまま。
  `pub def usesPositivePower(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade], bump: Option[Field]): Bool`
- Spec が割り算（BinOp.Div）を使うか（GLSL の sg_div を宣言するか）。Triplanar は重みの和で割るので使う。
  `pub def usesDiv(spec: Spec): Bool`
- 4×4 の Bayer のしきい値の場（Dither.bayer4 と同じ表。(行列の値 + 0.5) ÷ 16）。px・py は画素の座標（design の px）の場で、
  `pub def bayer4(px: Field, py: Field): Field`
- 8×8 の Bayer のしきい値の場（Dither.bayer8 と同じ表。(行列の値 + 0.5) ÷ 64）。px・py・原点は bayer4 と同じ。
  `pub def bayer8(px: Field, py: Field): Field`
- ベクトルの長さ。成分を並べて渡す（2 つなら xy、3 つなら xyz）。空なら 0。
  `pub def lengthOf(parts: List[Field]): Field`
- 長さ 1 にそろえた成分。長さ 0 のベクトルは 0 のまま（Div の 0 割りの決まり）。
  `pub def normalized(parts: List[Field]): List[Field]`
- field を、world の 2 軸 plane = (u に写す軸, v に写す軸) を uv として読ませる（Fbm・Worley など uv を読む場を
  `pub def atWorld(plane: (Axis3, Axis3), field: Field): Field`
- 材質（Spec と emission と metallicRoughness）が SceneColor か SceneDepthDifference（不透明の写し）を読むか。
  `pub def readsOpaqueCopy(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade]): Bool`
- 材質が頂点を動かした量（PositionOffset）を読むか（読む材質は、頂点を動かさなくても動かす版の頂点シェーダーで描く）。
  `pub def readsPositionOffset(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade]): Bool`
- Spec が World か Normal を読むか（Triplanar も両方を読む。2D の面に置くと 0 になるので知らせる物）。
  `pub def usesWorld3d(spec: Spec): Bool`
- 材質（Spec・自分で光る色 emission・metallic と roughness の場 metallicRoughness）の中の Param の名前。Spec の paramNames の後ろに、emission にだけ出てくる名前を
  `pub def materialParamNames(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade]): List[String]`
- materialParamNames に高さ場バンプマップ（bumpField）を加えた版。
  `pub def materialParamNamesWithBump(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade], bump: Option[Field]): List[String]`
- 色の Param を値の表の値の Const に置き換える（bindParams の色の版。emission を CPU で評価する前に通す）。
  `pub def bindShadeParams(params: Map[String, Float64], shade: Shade): Shade`
- 材質（Spec と emission）の中の (テクスチャ名, 補間) の組。Spec の texReads の後ろに、emission にだけ出てくる組を
  `pub def materialTexReads(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade]): List[(String, FilterMode)]`
- materialTexReads に高さ場バンプマップ（bumpField）を加えた版。
  `pub def materialTexReadsWithBump(spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade], bump: Option[Field]): List[(String, FilterMode)]`
- 材質の tex / blur のうち、materialTexReads の limit 組目より後ろの組を読む物を 0 の Const に置き換える
  `pub def limitMaterialTexReads(limit: Int32, spec: Spec, emission: Option[Shade], metallicRoughness: Option[Shade]): (Spec, Option[Shade], Option[Shade])`

## ShaderEval — `engine/src/shader/ShaderEval.flix`
- テクスチャ 1 枚ぶんの画素（ARGB・正立・行優先）。Tex ノードが CPU 側で標本する素材。
  `pub type alias TexData = Mip.TexData`
- Rgba16Float の Pass の画素（wgpu の TextureFormat::Rgba16Float の絵を CPU で持つ形）。
  `pub type alias HdrTexture = HdrTextureData`
- x を half（16bit の浮動小数）の精度に丸めた値（GPU の Rgba16Float の描き先が書く値。65504 を超えると無限大）。
  `pub def roundToHalf(x: Float64): Float64`
- width × height の画素（rgba = 1 画素に r, g, b, α の 4 つ・行優先）を half に丸めて凍らせる。足りない分は 0。
  `pub def hdrTextureOf(width: Int32, height: Int32, rgba: Vector[Float64]): HdrTexture`
- hdrTextureOf の、丸め終えた値を受ける版。halves は 1 画素に r, g, b, α の 4 つ・行優先で、どれも roundToHalf を通した値（長さは width × height × 4）。
  `pub def hdrTextureOfHalves(width: Int32, height: Int32, halves: Vector[Float32]): HdrTexture`
- 幅（テクセルの数）。
  `pub def hdrWidthOf(tex: HdrTexture): Int32`
- 高さ（テクセルの数）。
  `pub def hdrHeightOf(tex: HdrTexture): Int32`
- index 番目の値（index = (y × 幅 + x) × 4 + 成分。成分は r = 0・g = 1・b = 2・α = 3）。外なら 0。
  `pub def hdrChannelOf(tex: HdrTexture, index: Int32): Float64`
- 面の tex / blur の読み先の 1 枚（case の名前は RenderTarget.Format と同じ）。Rgba8Unorm = 8bit の絵（ファイル・Rgba8Unorm の Pass）・
  `pub enum TexImage { case Rgba8Unorm(TexData) case Rgba16Float(HdrTexture) }`
- 代表点 uv（0..1 目安）と時刻 t の最終色（Color の rgb。ここでは 0..1 に切らない — 1 を超える色の場や Rgba16Float の Pass を読む面は 1 を超え得る。切るのは書き込む側）。
  `pub def evalPixel(spec: ShaderDoc.Spec, uv: Vec2.Vec2, t: Float64): Color`
- 代表点のアルファ（Fill#alpha の場を評価）。
  `pub def evalAlpha(spec: ShaderDoc.Spec, uv: Vec2.Vec2, t: Float64): Float64`
- evalPixel のテクスチャつき版。texEnv は名前 → 画素（pass の生成結果など）。
  `pub def evalPixelTex(spec: ShaderDoc.Spec, uv: Vec2.Vec2, t: Float64, texEnv: Map[String, TexData]): Color`
- evalAlpha のテクスチャつき版。
  `pub def evalAlphaTex(spec: ShaderDoc.Spec, uv: Vec2.Vec2, t: Float64, texEnv: Map[String, TexData]): Float64`
- 色とアルファを一度に返す版（bindings の先行評価を色と α で共有する）。
  `pub def evalPixelAlphaTex(spec: ShaderDoc.Spec, uv: Vec2.Vec2, t: Float64, texEnv: Map[String, TexData]): (Color, Float64)`
- 場を Float64 へ（shared も tex も無い所で 1 点だけ）。
  `pub def evalField(field: ShaderDoc.Field, uv: Vec2.Vec2, t: Float64): Float64`
- 組み直した面。compile で作り、evalCompiled に画素ごとに渡す。
  `pub type alias CompiledSpec = Compiled`
- Spec を面 1 枚ぶん組み直す。texEnv の名前もここで引いておく（画素ごとに Map を引かない）。
  `pub def compile(spec: ShaderDoc.Spec, texEnv: Map[String, TexImage]): CompiledSpec`
- 3D の材質を組み直す材料。textures = tex / blur の読み先の絵の段の列（名前 → Mip.build の段。段 0 が元の絵。
  `pub type alias MaterialInput = { spec = ShaderDoc.Spec, emission = Option[ShaderDoc.Shade], metallicRoughness = Option[ShaderDoc.Shade], readsMaterialOcclusion = Bool, params = Map[String, Float64], textures = Map[String, Vector[TexData]], repeat = Bool }`
- 3D の材質（Scene3d.Material3d の spec・emission・metallicRoughness・params）を組み直す。Param は params の値の Const に置き換える
  `pub def compileMaterial(input: MaterialInput): CompiledSpec`
- compileMaterial の、不透明の写し copy（rgb = 色・a = 目からの直線の距離・行は下が 0）を SceneColor・SceneDepthDifference の葉が読める版。
  `pub def compileMaterialWithCopy(input: MaterialInput, copy: HdrTexture): CompiledSpec`
- 画素 1 つ（uv = (u, v)・時刻 t）の (r, g, b, α)。値は evalPixelAlphaTex と同じ。
  `pub def evalCompiled(compiled: CompiledSpec, u: Float64, v: Float64, t: Float64): (Float64, Float64, Float64, Float64)`
- 3D のメッシュの画素 1 つの入力。world = 画素の world の点・normal = 外向きの法線（長さは問わない）・
  `pub type alias SurfacePoint = { world = Vec3.Vec3, normal = Vec3.Vec3, uv = Vec2.Vec2, color = Color, offset = Vec3.Vec3 }`
- 3D のメッシュの画素 1 つ（時刻 t）の (r, g, b, α)。色は光を当てる前の色（albedo）。
  `pub def evalCompiled3d(compiled: CompiledSpec, point: SurfacePoint, t: Float64): (Float64, Float64, Float64, Float64)`
- 3D の材質の画素 1 つ: 光を当てる前の色（albedo）・α・自分で光る色（emission。無ければ黒）。
  `pub type alias MaterialSample = { albedo = Color, alpha = Float64, emission = Color, metallicRoughness = Option[(Float64, Float64)], materialOcclusion = Float64 }`
- evalCompiled3 に emission を足した版（bindings の評価を色・α・emission で共有する）。
  `pub def evalMaterial3d(compiled: CompiledSpec, point: SurfacePoint, t: Float64): MaterialSample`
- evalMaterial3 の、段つきの絵を lod で読む版。nextX・nextY = 右隣・下隣の画素の入力（隣が三角形の外でも、重みを外へ延ばした値）。
  `pub def evalMaterial3dMip(compiled: CompiledSpec, center: SurfacePoint, nextX: SurfacePoint, nextY: SurfacePoint, t: Float64): MaterialSample`
- evalMaterial3Mip の、写し（compileMaterialWithCopy で組んだ材質の葉 SceneColor・SceneDepthDifference）の画素ごとの入力つき版。
  `pub def evalMaterial3dMipCopy(compiled: CompiledSpec, center: SurfacePoint, nextX: SurfacePoint, nextY: SurfacePoint, t: Float64, fragX: Float64, fragY: Float64, bendX: Float64, bendY: Float64, viewDistance: Float64, viewY: Float64): MaterialSample`
- 段の列 chain の uv (u, v) の r・g・b を lod で読む（sampleMip と同じ読み方。3D の法線マップが読む）。
  `pub def sampleMipRgb(chain: Vector[TexData], sampling: { linear = Bool, repeat = Bool }, lod: Float64, u: Float64, v: Float64): (Float64, Float64, Float64)`
- sampleMipRgb の half の段の列の版（値は線形の量のまま・1 を超えても切らない）。
  `pub def sampleMipRgbHdr(chain: Vector[HdrTexture], sampling: { linear = Bool, repeat = Bool }, lod: Float64, u: Float64, v: Float64): (Float64, Float64, Float64)`
- fbmTile の period（マス数）。整数へ floor し、1 未満は 1。
  `pub def periodCells(p: Float64): Int32`

## ShaderGen — `engine/src/shader/ShaderGen.flix`
- vertex シェーダー（面 quad 1 枚・uv を渡すだけ）。Spec に依存しない固定ソース。
  `pub def vertexSource(): String`
- ノイズ関数の固定テンプレ（hash2 / worley / fbm）。Spec に依存しないので 1 度だけ pin し、
  `pub def preludeSource(): String`
- Spec 2 つの構造比較（program キャッシュの正当性の中核）。真 ⇒ compile は純関数なので GLSL も等しい。
  `pub def eqSpec(a: ShaderDoc.Spec, b: ShaderDoc.Spec): Bool`
- 2 つの材質（spec・自分で光る色 emission・metallic と roughness の場 metallicRoughness）が同じ GLSL を生むか（render_gl の材質の program キャッシュの鍵）。
  `pub def eqMaterial(specA: ShaderDoc.Spec, emissionA: Option[ShaderDoc.Shade], metallicRoughnessA: Option[ShaderDoc.Shade], specB: ShaderDoc.Spec, emissionB: Option[ShaderDoc.Shade], metallicRoughnessB: Option[ShaderDoc.Shade]): Bool`
- a と b が同じ物か（中身ではなく参照）。
  `pub def isSameSpec(a: ShaderDoc.Spec, b: ShaderDoc.Spec): Bool`
- 2 つの色（emission か metallicRoughness）が同じ物か（両方無いか、参照が同じ）。
  `pub def isSameEmission(a: Option[ShaderDoc.Shade], b: Option[ShaderDoc.Shade]): Bool`
- 材質（spec・emission・metallicRoughness）の中身の鍵。eqMaterial が真の 2 つは必ず同じ値になる（違う中身が同じ値になることはありうるので、
  `pub def hashMaterial(spec: ShaderDoc.Spec, emission: Option[ShaderDoc.Shade], metallicRoughness: Option[ShaderDoc.Shade]): Int64`
- Spec → fragment シェーダー全体（prelude + main）。uTime uniform を前提に持つ。
  `pub def compile(spec: ShaderDoc.Spec): String`
- 3D の材質を GLSL にした部品。render_gl の 3D の frag が、自分の光の計算の前に差し込む。
  `pub type alias MaterialGlsl = { uniforms = String, functions = String, paramNames = List[String], texReads = List[(String, ShaderDoc.FilterMode)], cutoutAlpha = String }`
- 3D の材質（spec・自分で光る色 emission・metallic と roughness を RGB の r と g に入れた色 metallicRoughness）の GLSL の部品。World / Normal / VertexColor は varying の vWorld / vNormal / vColor を、
  `pub def compile3d(spec: ShaderDoc.Spec, emission: Option[ShaderDoc.Shade], metallicRoughness: Option[ShaderDoc.Shade], materialOcclusion: Bool): MaterialGlsl`
- compile3d の、不透明の写し（SceneColor・SceneDepthDifference の元の絵）を読める版。opaqueCopy が真の時だけ、materialEval（と cutout の α）の引数が
  `pub def compile3dOpaqueCopy(spec: ShaderDoc.Spec, emission: Option[ShaderDoc.Shade], metallicRoughness: Option[ShaderDoc.Shade], materialOcclusion: Bool, opaqueCopy: Bool, screenReflections: Bool): MaterialGlsl`
- compile3dOpaqueCopy に GPU 高さ場バンプマップ（bumpField）を加えた版（None なら compile3dOpaqueCopy と 1 字も同じ）。
  `pub def compile3dWithBump(spec: ShaderDoc.Spec, emission: Option[ShaderDoc.Shade], metallicRoughness: Option[ShaderDoc.Shade], bumpField: Option[{ height = ShaderDoc.Field, strength = Float64 }], materialOcclusion: Bool, opaqueCopy: Bool, screenReflections: Bool): MaterialGlsl`
- materialEval の metalRough の成分の数（materialOcclusion なら 3 = metallic・roughness・AO・ほかは 2）。GLSL・WGSL の部品と、それを呼ぶ frag が同じ数を使う。
  `pub def metalRoughWidth(materialOcclusion: Bool): Int32`
- 3D の材質の段つきの読み。c = 読む座標（Spec の変換の後・REPEAT で 0..1 に戻す前）・levels = 段の数（1 なら段 0）。
  `pub def texMipSource(): String`
- 写しの上で反射の線を辿る（映り込みを ScreenSpace にした材質が読む。画面の上で等間隔に、写しの矩形の 3 つ目の値の歩数・二分 4 回・厚みは面までの距離の 5%。GLSL と WGSL と SoftRaster3d.Internal.ScreenReflections が同じ式）。
  `pub def ssrSource(): String`
- `pub def compileBody(spec: ShaderDoc.Spec): String`

## ShaderGen.Wgsl — `engine/src/shader/ShaderGen/Wgsl.flix`
- draw ごとの値の 1 つ（`SgValues` の欄。並びの順が uniform buffer の Float32 の位置）。
  `pub enum UniformSlot with Eq, ToString { case RectPosX case RectPosY case RectSizeX case RectSizeY case Time case Alpha case TexLevels(Int32) case Param(Int32) }`
- 2D の面の WGSL。module = 全部（入口は vs_main・fs_main）・functions = 入口を除いた物（`fn sg_surface(vUv: vec2f) -> vec4f` まで）・
  `pub type alias SurfaceWgsl = { module = String, functions = String, slots = List[UniformSlot], texReads = List[(String, ShaderDoc.FilterMode)] }`
- Spec → 2D の面の WGSL（式は ShaderGen.compile と同じ木から作る）。
  `pub def compile(spec: ShaderDoc.Spec): SurfaceWgsl`
- GL の射影の行列が出した clip の点を WebGPU の clip へ（z を -w..w から 0..w へ。x・y・w はそのまま）。
  `pub def clipFromGlSource(): String`
- 3D の材質の WGSL の部品。declarations = `SgValues` と絵の宣言（`@group(group)`）・functions = ノイズの関数と
  `pub type alias MaterialWgsl = { declarations = String, functions = String, slots = List[UniformSlot], paramNames = List[String], texReads = List[(String, ShaderDoc.FilterMode)], cutoutAlpha = String }`
- 3D の材質の WGSL（式は ShaderGen.compile3d と同じ木から作る）。group = `sg` と絵を置く bind group の番号。
  `pub def compile3d(spec: ShaderDoc.Spec, emission: Option[ShaderDoc.Shade], metallicRoughness: Option[ShaderDoc.Shade], materialOcclusion: Bool, group: Int32): MaterialWgsl`
- compile3d の、不透明の写しを読める版（ShaderGen.compile3dOpaqueCopy と同じ引数の増え方）。opaqueCopy が真の時だけ、materialEval と materialCutoutAlpha の引数が
  `pub def compile3dOpaqueCopy(spec: ShaderDoc.Spec, emission: Option[ShaderDoc.Shade], metallicRoughness: Option[ShaderDoc.Shade], materialOcclusion: Bool, group: Int32, opaqueCopy: Bool, screenReflections: Bool): MaterialWgsl`
- compile3dOpaqueCopy に GPU 高さ場バンプマップ（bumpField）を加えた版（None なら compile3dOpaqueCopy と 1 字も同じ）。
  `pub def compile3dWithBump(spec: ShaderDoc.Spec, emission: Option[ShaderDoc.Shade], metallicRoughness: Option[ShaderDoc.Shade], bumpField: Option[{ height = ShaderDoc.Field, strength = Float64 }], materialOcclusion: Bool, group: Int32, opaqueCopy: Bool, screenReflections: Bool): MaterialWgsl`
- 写しを読む材質の絵の binding（色の絵 = この番号・sampler = +1・矩形 = +2）。絵を読む材質の binding（1 + 2k）の後ろ。
  `pub def copyBinding(): Int32`
- 欄の WGSL の名前（GLSL の uniform と同じ名前）。
  `pub def slotName(slot: UniformSlot): String`
- 3D の材質の mip のレベルを選ぶ読み（ShaderGen.texMipSource と同じ式。上下は返さない）。
  `pub def texMipSource(): String`

## ShaderJson — `engine/src/shader/ShaderJson.flix`
- JSON をトップレベルの Spec へ読み取る。壊れていれば Err（パス付きの説明）。
  `pub def parse(json: Json): Result[JsonError, ShaderDoc.Spec]`
- parse の「色を名前で書ける」版。palette は色票の名前 → 実色で、JSON 側は
  `pub def parseWith(palette: Map[String, Color], json: Json): Result[JsonError, ShaderDoc.Spec]`
- `pub def toJson(spec: ShaderDoc.Spec): Json`
- path を読んで Spec にする（読めない・崩れているときは Err）。フォールバックは呼び側が
  `pub def load(path: String): Result[JsonError, ShaderDoc.Spec] \ Fs.FileRead`
- load の「色を名前で書ける」版（parseWith を通す）。theme から作った色票を渡す。
  `pub def loadWith(palette: Map[String, Color], path: String): Result[JsonError, ShaderDoc.Spec] \ Fs.FileRead`
- path を読み、読めない・語彙が違うときは fallback の面へ落とす（fail-open）。
  `pub def loadOr(fallback: ShaderDoc.Spec, path: String): ShaderDoc.Spec \ Fs.FileRead`
- loadOr の「色を名前で書ける」版。
  `pub def loadOrWith(palette: Map[String, Color], fallback: ShaderDoc.Spec, path: String): ShaderDoc.Spec \ Fs.FileRead`

## ShaderText — `engine/src/shader/ShaderText.flix`
- 字が括弧なしで演算子の子に置ける形か（名前・数・欄の読み・添字・呼び出しだけで、括弧の外に空白も演算子も無い）。
  `pub def isAtomText(text: String): Bool`

## Simulation3d — `engine/src/scene3d/Simulation3d.flix`
- 要素（count 個）の仕事の目印。出口は 1 体ごとの値の表（MultiMesh と同じ描く道）。
  `pub enum Elements { case Elements }`
- 群れ（Boids）の規則。毎コマ変えてよい（作り直さない）。長さは world の単位・速さは単位 / 秒・力は単位 / 秒²。
  `pub type alias FlockRules = { neighborRadius = Float64, separationRadius = Float64, cohesion = Float64, alignment = Float64, separation = Float64, maxSpeed = Float64, maxForce = Float64, margin = Float64, target = Option[Vec3.Vec3], targetWeight = Float64 }`
- 仕事の規則（閉じた型。中身はデータで、関数も kernel の名前も持たない）。
  `pub type alias Preset[k] = PresetData[k]`
- 仕事の宣言（閉じた型）。
  `pub type alias Simulation3d[k] = SimulationData[k]`

## Skin3d — `engine/src/scene3d/Skin3d.flix`
- ジョイント 1 本の局所の姿勢（親のジョイントの座標で。根は rootTransform の座標で）。
  `pub type alias JointPose = { translation = Vec3.Vec3, rotation = Quat.Quat, scale = Vec3.Vec3 }`
- `pub type alias Skin3d = SkinData`
- 1 体のジョイントの上限。GL の joint texture の 1 行（64 × mat4）と CPU が同じ値を使う。
  `pub def maxJoints(): Int32`
- names・parents（-1 が根。親の番号は自分より小さい）・レストポーズ・逆バインド行列から作る。
  `pub def make(spec: { names = Vector[String], parents = Vector[Int32], rest = Vector[JointPose], inverseBinds = Option[Vector[Mat4.Mat4]], rootTransform = Mat4.Mat4 }): Result[String, Skin3d]`
- ジョイントごとの「根からの行列」（rootTransform は掛けない）。parents は親が子より先の並び。
  `pub def jointWorlds(parents: Vector[Int32], local: Vector[JointPose]): Vector[Mat4.Mat4]`
- ジョイントごとの「根からの向き」（回転だけを親から順に重ねた物。rootTransform と倍率は入らない）。
  `pub def jointWorldRotations(parents: Vector[Int32], local: Vector[JointPose]): Vector[Quat.Quat]`
- rotationOf が向きを返すジョイントの「根からの向き」がその値になるように、局所の姿勢 local の回転を直す。
  `pub def withWorldRotations(parents: Vector[Int32], rotationOf: Int32 -> Option[Quat.Quat], local: Vector[JointPose]): Vector[JointPose]`
- 局所の姿勢の行列（平行移動 × 回転 × 倍率）。
  `pub def jointPoseToMat4(p: JointPose): Mat4.Mat4`
- `pub def jointCount(s: Skin3d): Int32`
- 名前からジョイントの番号（同じ名前が 2 つあれば前の物）。
  `pub def jointIndex(s: Skin3d, name: String): Option[Int32]`
- ジョイントの名前（番号の順）。
  `pub def names(s: Skin3d): Vector[String]`
- 親の番号（根は -1）。
  `pub def parents(s: Skin3d): Vector[Int32]`
- `pub def restPose(s: Skin3d): Vector[JointPose]`
- 逆バインド行列（番号の順）。
  `pub def inverseBinds(s: Skin3d): Vector[Mat4.Mat4]`
- `pub def rootTransform(s: Skin3d): Mat4.Mat4`

## Sort — `engine/src/core/Sort.flix`
- 鍵の小さい順。鍵が同じ物は来た順のまま。鍵は 1 要素につき 1 回だけ作る。
  `pub def sortStableBy(keyOf: a -> k, xs: List[a]): List[a] with Order[k]`
- 比べる関数で並べる。EqualTo の物は来た順のまま。
  `pub def sortStableWith(cmp: (a, a) -> Comparison, xs: List[a]): List[a]`
- 要素そのものの小さい順。同じ物は来た順のまま。
  `pub def sortStable(xs: List[a]): List[a] with Order[a]`

## SphericalHarmonics — `engine/src/scene3d/SphericalHarmonics.flix`
- `pub type alias SphericalHarmonics = SphericalHarmonicsData`
- 正距円筒の景色の絵 t から求める（絵ごとに 1 回だけ求め、2 回目からは控えを返す）。機種の側の絵（PlatformImage）は画素が無いので None。
  `pub def fromEquirectangular(t: Texture3d.Texture3d): Option[SphericalHarmonics]`
- 係数 9 個（線形の rgb を x・y・z に入れた物。並びは型の doc の基底の順）から作る。9 個でない・NaN か無限がある、は Err。
  `pub def fromCoefficients(cs: List[Vec3.Vec3]): Result[String, SphericalHarmonics]`
- 係数 9 個（fromCoefficients と同じ並び）。
  `pub def coefficientsOf(sh: SphericalHarmonics): List[Vec3.Vec3]`
- 向き n（長さ 1）の面が受ける拡散の光（線形の rgb・負は 0）。3 つの描き手の光の式（LightModel3d の木）と同じ式。
  `pub def irradianceAt(sh: SphericalHarmonics, n: Vec3.Vec3): (Float64, Float64, Float64)`

## Splash — `engine/src/render2d/Splash.flix`
- 起動画面 1 枚の見え方。
  `pub type alias View = { design = Vec2.Vec2, atlas = FontAtlas, logoSize = Vec2.Vec2, phase = String, ratio = Option[Float64], turns = Float64 }`
- 組み込みの素材で埋めた見え方。フォントもロゴも決まっているので、
  `pub def bootView(design: Vec2.Vec2, phase: String, ratio: Option[Float64], turns: Float64): View`
- 起動画面 1 枚を描画命令にする。
  `pub def drawables(v: View): List[GameEngine.Drawable]`
- 0..1 に収めた進み具合。本数が 0 以下なら None（＝まだ何本あるか分からない）。
  `pub def clampRatio(done: Int32, total: Int32): Option[Float64]`
- 流れるバーの位置。1 秒で 1 周する。
  `pub def turnsOf(elapsedSec: Float64): Float64`

## Sprite — `engine/src/render2d/drawable/Sprite.flix`
- デフォルト値で Sprite を生成する（テクスチャ全体を表示）
  `pub def make(texture: String, position: Vec2.Vec2, scale: Vec2.Vec2): Sprite`
- 埋め込んだ Transform 部品を取り出す
  `pub def transform(sprite: Sprite): Transform`
- Transform 部品に関数を適用して差し替える
  `pub def mapTransform(f: Transform -> Transform \ ef, sprite: Sprite): Sprite \ ef`
- 埋め込んだ Visual 部品を取り出す
  `pub def visual(sprite: Sprite): Visual`
- Visual 部品に関数を適用して差し替える
  `pub def mapVisual(f: Visual -> Visual \ ef, sprite: Sprite): Sprite \ ef`
- 不透明度を設定する（0.0 = 完全透明、1.0 = 不透明）
  `pub def setAlpha(alpha: Float64, sprite: Sprite): Sprite`
- 水平反転を設定する
  `pub def setFlipH(h: Bool, sprite: Sprite): Sprite`
- テクスチャ内の切り出し矩形を設定する。None ならテクスチャ全体を使う
  `pub def setSourceRect(rect: Option[Rect2.Rect2], sprite: Sprite): Sprite`
- 格子分割の列数を設定する（スプライトシート用）
  `pub def setHframes(hframes: Int32, sprite: Sprite): Sprite`
- 格子分割の行数を設定する（スプライトシート用）
  `pub def setVframes(vframes: Int32, sprite: Sprite): Sprite`
- 表示セル index を設定する。frame = row * hframes + col
  `pub def setFrame(frame: Int32, sprite: Sprite): Sprite`
- 描画オフセット (centered 基準点からのずれ) を設定する
  `pub def setOffset(offset: Vec2.Vec2, sprite: Sprite): Sprite`
- Sprite を Drawable に変換する。
  `pub def toDrawable(sprite: Sprite, globalPos: Vec2.Vec2): GameEngine.Drawable \ Platform.GpuResources`
- sourceRect / hframes / vframes / frame と元テクスチャサイズから
  `pub def computeUv(sprite: Sprite, textureSize: Vec2.Vec2): {uvOffset = Vec2.Vec2, uvScale = Vec2.Vec2}`

## SpriteFrames — `engine/src/render2d/drawable/SpriteFrames.flix`
- 1 フレームの定義
  `pub type alias Frame = { texture = String, sourceRect = Option[Rect2.Rect2], duration = Float64 }`
- 1 アニメーションの定義
  `pub type alias Animation = { loop = Bool, speed = Float64, frames = List[Frame] }`
- 空の SpriteFrames を生成する
  `pub def empty(): SpriteFrames`
- アニメーションを追加する（同名なら上書き）
  `pub def addAnimation(name: String, animation: Animation, spriteFrames: SpriteFrames): SpriteFrames`
- 指定したアニメーションを取得する
  `pub def getAnimation(name: String, spriteFrames: SpriteFrames): Option[Animation]`
- アニメーション名の一覧を返す
  `pub def animationNames(spriteFrames: SpriteFrames): List[String]`
- 指定アニメ・フレーム index のテクスチャ名を返す（範囲外なら None）
  `pub def frameTexture(name: String, frame: Int32, spriteFrames: SpriteFrames): Option[String]`
- 指定アニメ・フレーム index の sourceRect（切り出し矩形）を返す。
  `pub def frameRegion(name: String, frame: Int32, spriteFrames: SpriteFrames): Option[Rect2.Rect2]`

## StateHash — `engine/src/core/StateHash.flix`
- 流している途中の指紋。中身は toInt64 で読む。
  `pub type alias StateHash = StateHashOf`
- 何も流していない指紋（FNV-1a の 64 bit の初期値）。
  `pub def start(): StateHash`
- 64 bit の語を 1 つ流す。
  `pub def combineInt64(word: Int64, h: StateHash): StateHash`
- `pub def combineInt32(word: Int32, h: StateHash): StateHash`
- `pub def combineBool(b: Bool, h: StateHash): StateHash`
- Float64 のビットを流す（NaN は 1 つのビットに、-0.0 は 0.0 にまとめて流す）。
  `pub def combineFloat64(x: Float64, h: StateHash): StateHash`
- `pub def toInt64(h: StateHash): Int64`

## Suggest — `engine/src/core/Suggest.flix`
- a と b の編集距離（大文字小文字は区別しない）。隣り合う 2 字の入れ替え（tpa → tap）も 1 と数える。
  `pub def distance(a: String, b: String): Int32`
- known のうち name に近い名前（距離 2 以内（3 字以下の名前は 1 以内）か、2 字以上の頭が同じ物）を近い順に 3 つまで。
  `pub def near(name: String, known: List[String]): List[String]`
- 知らせの後ろに付ける 1 句: 近い名前があれば「（もしかして: a / b）」、無ければ使える名前を 12 個まで。
  `pub def hint(name: String, known: List[String]): String`

## Surface3d — `engine/src/scene3d/Surface3d.flix`
- 反射は octahedral map（+Z が中央、+Y が下）。拡散は各軸の半球を余弦加重平均した線形色。
  `pub type alias Probe = {texture = String, px = Color, nx = Color, py = Color, ny = Color, pz = Color, nz = Color}`
- Brushed の axis はワールド空間の加工方向。Glass の distortion は画面幅に対する UV 変位。
  `pub enum Layer { case Ordinary case Brushed({axis = Vec3.Vec3, anisotropy = Float64}) case Cloth({sheen = Float64}) case Glass({ior = Float64, distortion = Float64}) }`
- albedo と roughness は任意の場。light は面から代表光源への方向。bounce と reflection はプローブの寄与。
  `pub type alias Settings = {albedo = {r = F, g = F, b = F}, metallic = F, roughness = F, layer = Layer, probe = Probe, bounce = Float64, reflection = Float64, wear = Float64, light = Vec3.Vec3}`
- 正方形タイルの八面体マップを左上から行順に並べる。frame は小数のインデックス、inset はタイル内の片側の余白率。
  `pub type alias Atlas = {columns = Int32, rows = Int32, inset = Float64, frame = F}`
- 明示的に選んだ材質だけを組む。法線マップ・上塗りは戻り値に Scene3d の既存 API で足せる。
  `pub def material(s: Settings): Scene3d.Material3d`
- probe.texture の連続する2枚を線形光で補間する。frame に Param を使えば移動時の再コンパイルを避けられる。
  `pub def materialWithAtlas(atlas: Atlas, s: Settings): Scene3d.Material3d`
- 描画直前にカメラの位置を渡す。他の材質と既存のパラメータには触れない。
  `pub def view(eye: Vec3.Vec3, item: Scene3d.Instance3d): Scene3d.Instance3d`
- 背景を屈折して映すガラス。透過率は線形 RGB、distortion は UV 単位。
  `pub def glass(g: {transmittance = {r = Float64, g = Float64, b = Float64}, distortion = Float64, roughness = Float64}): Scene3d.Material3d`

## SurfaceField — `engine/src/scene3d/SurfaceField.flix`
- ヘアラインの高さ。axis は筋を横切る UV 軸。整数周期で境界の高さと傾きを揃える。
  `pub def brushed(axis: ShaderDoc.Axis, cycles: Int32): ShaderDoc.Field`
- UV 中心 (0.5,0.5)、外寸 1 の角丸矩形の符号付き距離。内側が負。radius = 0.5 で円。
  `pub def roundedRectSdf(radius: Float64): ShaderDoc.Field`
- 距離場の内側を盛り上げる面取り。withBumpField の高さやマスクに使う。
  `pub def bevel(distance: ShaderDoc.Field, width: Float64): ShaderDoc.Field`

## SyncTrack — `engine/src/scene3d/SyncTrack.flix`
- `pub type alias SyncTrack = TrackData`
- 混ぜるクリップの組。1 サイクルの印の並びがそろった物だけ（group が確かめる）。
  `pub type alias SyncGroup = GroupData`
- duration = ループの長さ（秒。AnimationClip3d.duration(clip) を渡す）。markers = (名前, 秒) の列。秒は増える順で 0 以上 duration 未満（終わりちょうどの印は 0 秒と書く）。
  `pub def make(spec: { duration = Float64, cycles = Int32, first = String, markers = List[(String, Float64)] }): Result[String, SyncTrack]`
- 混ぜるクリップの組を作る。1 サイクルの印の並びが 1 本でも違えば Err。サイクルの数は違ってよい。読み込みで 1 回作る。
  `pub def group(tracks: List[SyncTrack]): Result[String, SyncGroup]`
- weights の割合で混ぜた時の、dt 秒後の位相。weights は group に渡した順（足りない分は 0・余りは捨てる）。
  `pub def advance(g: SyncGroup, weights: List[Float64], dt: Float64, phase: Float64): Float64`
- 位相 phase から next までの、クリップの時刻の組 (t0, t1)。t0 は 0 以上 duration 未満。
  `pub def timeSpanAt(t: SyncTrack, phase: Float64, next: Float64): (Float64, Float64)`
- 印 name の位相（0 以上 1 未満）。動作の終わりで着いている足から歩き出す時などに、位相の始まりへ使う。同じ名前が 2 つあれば前の物。
  `pub def phaseOf(t: SyncTrack, name: String): Option[Float64]`

## Text — `engine/src/render2d/Text.flix`
- テキストとフォントアトラスから Text を生成する。
  `pub def make(text: String, fontAtlas: FontAtlas, fontSize: Float64): Text`
- 折り返し幅（表示 px）を設定する。この幅を超える字は次の行へ送られる。
  `pub def setWrapWidth(wrapWidth: Option[Float64], label: Text): Text`
- 埋め込んだ Transform 部品を取り出す
  `pub def transform(label: Text): Transform`
- Transform 部品に関数を適用して差し替える
  `pub def mapTransform(f: Transform -> Transform \ ef, label: Text): Text \ ef`
- 埋め込んだ Visual 部品を取り出す
  `pub def visual(label: Text): Visual`
- Visual 部品に関数を適用して差し替える
  `pub def mapVisual(f: Visual -> Visual \ ef, label: Text): Text \ ef`
- テキストを設定する
  `pub def setText(text: String, label: Text): Text`
- 横方向アライメントを設定する
  `pub def setHorizontalAlignment(alignment: HorizontalAlignment, label: Text): Text`
- 縦方向アライメントを設定する
  `pub def setVerticalAlignment(alignment: VerticalAlignment, label: Text): Text`
- テキストを描画したときに占める表示サイズを返す。
  `pub def measure(label: Text): Vec2.Vec2`
- 行内テキスト幅 (lineWidth) と horizontalAlignment から、グリフ列に適用する
  `pub def horizontalOffsetFor(alignment: HorizontalAlignment, lineWidth: Float64): Float64`
- 全行の合計高さ (totalHeight) と verticalAlignment から、テキストブロック全体に
  `pub def verticalOffsetFor(alignment: VerticalAlignment, totalHeight: Float64): Float64`
- テキストから Drawable のリストを生成する。
  `pub def toDrawables(label: Text, globalPos: Vec2.Vec2): List[GameEngine.Drawable]`
- style の層を下から順に、文字列全体で 1 層ずつ並べた Drawable の列。
  `pub def toLayerDrawables(o: { style = LayerStyle.LayerStyle, alpha = Float64, rotation = Float64 }, label: Text, globalPos: Vec2.Vec2): List[GameEngine.Drawable]`
- 1 行を切れ端に分けて、行の左端からの位置へ置く版。層は切れ端をまたいで下から順に重なる。
  `pub def toSpreadLayerDrawables(o: { style = LayerStyle.LayerStyle, alpha = Float64, rotation = Float64 }, pieces: List[(Text, Float64)], globalPos: Vec2.Vec2): List[GameEngine.Drawable]`

## TextLayout — `engine/src/core/TextLayout.flix`
- 文字を 0 以上の Unicode 番号に直す。
  `pub def charToCodePoint(ch: Char): Int32`
- 1 行のテキストを中央に置くための、横方向のずらし量。
  `pub def centerOffset(totalAdvance: Float64, scale: Float64): Float64`
- 各文字の送り幅の合計（＝テキスト全体の幅。ベイク基準の単位）。
  `pub def totalAdvance(advances: List[Float64]): Float64`
- 改行文字でテキストを行に分ける。
  `pub def splitLines(text: String): List[List[Char]]`
- 各文字を置くペン位置。折り返し幅を超えたら次の行へ送る。
  `pub def layoutPositions(advances: List[Float64], wrapWidth: Float64, scale: Float64, lineHeight: Float64): List[(Float64, Float64)]`
- 1 文字ぶんの寸法と、アトラス上の切り出し位置。
  `pub type alias GlyphMetrics = { xOff = Float64, yOff = Float64, glyphW = Float64, glyphH = Float64, advance = Float64, s0 = Float64, t0 = Float64, s1 = Float64, t1 = Float64 }`
- 1 文字を画面上で囲む四角の範囲（左上と右下）。
  `pub type alias QuadBounds = { x0 = Float64, y0 = Float64, x1 = Float64, y1 = Float64 }`
- ペン位置に置いた 1 文字が、画面上で占める四角の範囲を求める。
  `pub def glyphQuadBounds(penPos: (Float64, Float64), glyph: GlyphMetrics, scale: Float64, basePos: Vec2.Vec2, offsetX: Float64): QuadBounds`
- 折り返した結果、何行になるかを数える。
  `pub def lineCount(advances: List[Float64], wrapWidth: Float64, scale: Float64, lineHeight: Float64): Int32`

## TextSplit — `engine/src/core/TextSplit.flix`
- s を区切りの字 sep で分ける。区切りは正規表現でなく字のまま見る。
  `pub def split(sep: String, s: String): List[String]`
- s を行に分ける。改行は \r\n・\n・\r のどれでも 1 つ。空の s は Nil・末尾に続く空の行は捨てる。
  `pub def lines(s: String): List[String]`

## Texture3d — `engine/src/scene3d/Texture3d.flix`
- 絵の画素の在りか。Argb = ARGB の並び（行優先・行 0 が絵の上）・PlatformImage(key) = 機種の側に解いて持つ絵
  `pub enum Source with Eq, ToString { case Argb(Vector[Int32]) case PlatformImage(String) case Rgba16Float(Vector[Int16]) }`
- 絵の画素の形式（RenderTarget.Format と同じ字）。Rgba8Unorm = 8bit の絵（ARGB と機種の側の絵）・Rgba16Float = half の絵（decodeHdr・fromRgba16Float）。
  `pub enum Format with Eq, ToString { case Rgba8Unorm case Rgba16Float }`
- width × height・source = 画素の在りか・key = 中身の 64 bit の鍵（ContentHash。寸法と画素・PlatformImage は寸法と key の字）・
  `pub type alias ComputeGrid = { hz = Int32, step = String, resolve = String, a = Float64, b = Float64, c = Float64 }`
- `pub type alias Texture3d = Texture3dData`
- 辺の上限（GL 3.3 が約束する大きさより大きいが、今の GPU なら作れる）。
  `pub def maxSide(): Int32`
- 繰り返し貼れる高さ（行優先、単位は画素）から接空間の法線マップを作る。
  `pub def normalFromHeights(width: Int32, height: Int32, heights: Vector[Float64]): Result[String, Texture3d]`
- ARGB（行優先・行 0 が絵の上）から作る。数の食い違い・辺が 0 以下・辺が maxSide() を超える、は Err。
  `pub def fromArgb(width: Int32, height: Int32, argb: Vector[Int32]): Result[String, Texture3d]`
- 機種の側に解いて持つ絵から作る（ImageData.ImageDecoder の platformImage が返した物）。辺の決まりは fromArgb と同じ。
  `pub def fromPlatformImage(image: ImageData.PlatformImage): Result[String, Texture3d]`
- rgba（1 画素 r, g, b, α の 4 つ・行優先・行 0 が絵の上・線形の量）を half に丸めて作る（作った HDR の絵・空の色から作る景色）。
  `pub def fromRgba16Float(width: Int32, height: Int32, rgba: Vector[Float64]): Result[String, Texture3d]`
- Radiance の .hdr（Poly Haven・Blender が書く RGBE）のバイトから、1 を超える明るさのまま half の絵を作る（three.js の HDRLoader）。
  `pub def decodeHdr(bytes: Vector[Int8]): Result[String, Texture3d]`
- 絵の画素の形式（機種の側の絵は Rgba8Unorm）。
  `pub def formatOf(t: Texture3d): Format`
- 解いた絵から作る（決まりは fromArgb と同じ）。
  `pub def fromImage(image: ImageData.ImageData): Result[String, Texture3d]`
- PNG / JPEG のバイトを decoder で画素に戻して作る（decoder は LoadProgress.imageDecoder() で受け取る）。
  `pub def decodeUsing(decoder: ImageData.ImageDecoder, bytes: Vector[Int8]): Result[String, Texture3d] \ IO`
- 道 path から読んだバイト bytes の絵。機種が道の絵を自分の側に持てるなら（decoder の platformImage）それを使い、
  `pub def decodeAtUsing(decoder: ImageData.ImageDecoder, path: String, bytes: Vector[Int8]): Result[String, Texture3d] \ IO`
- `pub def width(t: Texture3d): Int32`
- `pub def height(t: Texture3d): Int32`
- 計算結果を材質から読めるようにする。初期画像の寸法が計算の解像度になる。
  `pub def withComputeGrid(grid: ComputeGrid, t: Texture3d): Texture3d`
- WGSL の binding 2 を array<vec4f,16> として読む時の追加値の上限。先頭は (時刻,a,b,c)。
  `pub def maxGridInputs(): Int32`
- 固定値を先頭の vec4f に続けて送る。未指定の末尾は 0。固定値が違う格子は同じ画像でも別に計算する。
  `pub def withComputeGridParams(grid: ComputeGrid, values: Vector[Float64], t: Texture3d): Result[String, Texture3d]`
- 格子の状態を保ち、追加値を全て置き換える。次に進める全ステップで同じ値を使い、同じ時刻の描画では更新しない。
  `pub def withGridInputs(values: Vector[Float64], t: Texture3d): Result[String, Texture3d]`
- 次に送る追加値。格子がない場合は空。
  `pub def gridInputsOf(t: Texture3d): Vector[Float64]`
- 計算で更新する材質テクスチャの設定。
  `pub def computeGridOf(t: Texture3d): Option[ComputeGrid]`
- 画素の在りか。
  `pub def sourceOf(t: Texture3d): Source`
- 中身の鍵（64 bit の 16 進 16 字・ContentHash）。同じ画素なら同じ字になる。違う画素が同じ字になることはありうるので、
  `pub def contentHash(t: Texture3d): String`
- 中身の SHA-256（16 進 64 字。Argb は寸法と画素・PlatformImage は寸法と key の字・Rgba16Float は寸法と half のビット）。
  `pub def contentSha256(t: Texture3d): String`
- a と b が同じ中身か（寸法と在りかの種類が同じで、画素・half のビット・機種の側の絵の key が同じ）。
  `pub def isSameContent(a: Texture3d, b: Texture3d): Bool`
- 材質の Tex の読み先の名前（"tex3d:" + 中身の 64 bit の鍵の 16 進 16 字）。場面の textures に入れた絵はこの名前で引く。
  `pub def name(t: Texture3d): String`
- 場面の textures から引く名前の頭（GL と CPU が名前の引き分けに使う）。
  `pub def namePrefix(): String`
- 長い辺が maxSide 以下になるまで半分にした絵（mip の段を作るのと同じ縮め方。もう収まっていれば t のまま）。
  `pub def limitSize(maxSide: Int32, t: Texture3d): Texture3d`
- 8bit の絵の値の意味。Srgb = sRGB の曲線で書いた値（Blender の PNG・色の絵）・Linear = 値がそのまま量（法線マップ・数値の絵）。
  `pub enum ColorSpace with Eq, Order, Hash, ToString { case Srgb case Linear }`
- 3D の描き手が絵を貼る使い方（段の平均の仕方を決める）。MaterialTexture = 材質の色の絵（Srgb として平均する）・
  `pub enum TextureUse with Eq, Order, Hash, ToString { case MaterialTexture case NormalMap case Lightmap(ColorSpace) }`
- 3D の色を線形の量で計算する描き手が、使い方 textureUse の絵の段を平均する時の色空間（GL と CPU が同じ判定を使う）。
  `pub def mipSpaceOf(textureUse: TextureUse): ColorSpace`
- 色空間 space の絵の段の平均の仕方（Mip.build に渡す）。
  `pub def mipAverageOf(space: ColorSpace): Mip.Average`
- sRGB の曲線で書いた値 s（0〜1）を線形の量へ戻す（区分の式: s ≦ 0.04045 は s / 12.92、ほかは ((s + 0.055) / 1.055)^2.4）。
  `pub def srgbToLinear(s: Float64): Float64`
- 線形の量 l を sRGB の曲線の値へ（l ≦ 0.0031308 は 12.92 l、ほかは 1.055 l^(1/2.4) − 0.055）。1 を超えても同じ式で返し、負は 0。
  `pub def linearToSrgb(l: Float64): Float64`
- 色の 3 成分をそれぞれ srgbToLinear で線形の量へ戻した色（1 を超える成分も同じ式で伸ばす）。
  `pub def srgbToLinearColor(c: Color): Color`
- `pub type alias ColorLut = ColorLutData`
- 表の段の数（表の点は 0 から 1 まで lutSteps() + 1 個）。
  `pub def lutSteps(): Int32`
- srgbToLinear と linearToSrgb の表を作る（場面を描く前に 1 回）。
  `pub def colorLut(): ColorLut`
- srgbToLinear の表の版（0〜1 の外は式のまま）。
  `pub def srgbToLinearLut(lut: ColorLut, s: Float64): Float64`
- linearToSrgb の表の版（0〜1 の外は式のまま。負は 0・1 を超えても切らない）。
  `pub def linearToSrgbLut(lut: ColorLut, l: Float64): Float64`
- srgbToLinear と同じ式の GLSL の関数（float → float）。名前は呼ぶ側が決める（ShaderGen の sg_ と重ねない）。
  `pub def srgbToLinearGlsl(name: String): String`
- linearToSrgb と同じ式の GLSL の関数（float → float。負は 0・1 を超えても切らない）。
  `pub def linearToSrgbGlsl(name: String): String`
- srgbToLinearGlsl の WGSL の版（f32 → f32。式は同じ）。
  `pub def srgbToLinearWgsl(name: String): String`
- linearToSrgbGlsl の WGSL の版（f32 → f32。式は同じ）。
  `pub def linearToSrgbWgsl(name: String): String`

## TileLayer — `engine/src/render2d/TileLayer.flix`
- 色変調なし（白 = テクスチャの色のまま）。tint の既定値として使う。
  `pub def noTint(): Color`
- TileLayer を TileMapRenderCmd に変換する。
  `pub def toRenderCmd(layerScreenPos: Vec2.Vec2, tileScale: Vec2.Vec2, tileMap: TileLayer): GameEngine.TileMapRenderCmd`
- デフォルト値で TileLayer を構築するビルドヘルパー
  `pub def make(config: { tileSet = Tileset, tiles = List[TileData], collisionCells = List[Vec2.Vec2], gridSize = {x = Int32, y = Int32} }): TileLayer`
- 埋め込んだ Transform 部品を取り出す
  `pub def transform(tileMap: TileLayer): Transform`
- Transform 部品に関数を適用して差し替える
  `pub def mapTransform(f: Transform -> Transform \ ef, tileMap: TileLayer): TileLayer \ ef`
- 埋め込んだ Visual 部品を取り出す
  `pub def visual(tileMap: TileLayer): Visual`
- Visual 部品に関数を適用して差し替える
  `pub def mapVisual(f: Visual -> Visual \ ef, tileMap: TileLayer): TileLayer \ ef`
- タイル 1 マスの一辺（ピクセル）のショートカット（タイル正方形）
  `pub def tileSize(tileMap: TileLayer): Float64`
- 使用中のマス範囲を矩形で返す。position は (0,0) 固定、size は gridSize。
  `pub def usedRect(tileMap: TileLayer): { position = {x = Int32, y = Int32}, size = {x = Int32, y = Int32} }`
- マス座標 → セル中心のローカルピクセル座標（Grid.cellCenterOf と同じ決まり）。
  `pub def cellCenterOf(coords: {x = Int32, y = Int32}, tileMap: TileLayer): Vec2.Vec2`
- 指定マスのソース ID を返す。空セル（範囲外含む）: -1、壁セル: 0
  `pub def sourceIdAt(coords: {x = Int32, y = Int32}, tileMap: TileLayer): Int32`
- 範囲チェック: usedRect 内に収まるか
  `pub def isInBounds(coords: {x = Int32, y = Int32}, tileMap: TileLayer): Bool`
- 衝突セルか（sourceIdAt(coords, layer) != -1 の薄いラッパ）
  `pub def isWall(coords: {x = Int32, y = Int32}, tileMap: TileLayer): Bool`
- 範囲内 かつ 壁でない ⇒ 床
  `pub def isFloor(coords: {x = Int32, y = Int32}, tileMap: TileLayer): Bool`
- GPU リソースハンドルを設定する（tilemap loader が initTileBuffer の結果を書き込む）
  `pub def withGpuResources(tileVaoId: GpuHandle.TileVao, tileCount: Int32, tileMap: TileLayer): TileLayer`
- TileData のリストを GPU インスタンス (TileInstance) のリストに変換する。
  `pub def buildInstances(tiles: List[TileData], tileSet: Tileset, tileSize: Float64): List[GameEngine.TileInstance]`

## TileSetAtlasSource — `engine/src/render2d/Tileset.flix`
- margin/spacing のデフォルトを 0 として生成する。
  `pub def make(config: { textureName = String, marginX = Float64, marginY = Float64, spacingX = Float64, spacingY = Float64 }): TileSetAtlasSource`

## Tileset — `engine/src/render2d/Tileset.flix`
- `pub def make(source: TileSetAtlasSource): Tileset`
- タイル 1 マスの一辺（ピクセル）。本プロジェクトはタイル正方形なので Float64 単一値
  `pub def tileSize(tileSet: Tileset): Float64`

## Transform — `engine/src/render2d/Transform.flix`
- 変換なしの初期値（原点・無回転・等倍・せん断なし）。
  `pub def identity(): Transform`
- 位置を取得する
  `pub def getPosition(t: Transform): Vec2.Vec2`
- 位置を設定する
  `pub def setPosition(position: Vec2.Vec2, t: Transform): Transform`
- 回転（ラジアン）を取得する
  `pub def getRotation(t: Transform): Float64`
- 回転（ラジアン）を設定する
  `pub def setRotation(rotation: Float64, t: Transform): Transform`
- スケールを取得する
  `pub def getScale(t: Transform): Vec2.Vec2`
- スケールを設定する
  `pub def setScale(scale: Vec2.Vec2, t: Transform): Transform`
- ローカル座標系でオフセット分だけ移動する
  `pub def translate(offset: Vec2.Vec2, t: Transform): Transform`
- 現在の回転に加算する（ラジアン）
  `pub def rotate(radians: Float64, t: Transform): Transform`
- 現在のスケールにベクトルを乗算する
  `pub def applyScale(ratio: Vec2.Vec2, t: Transform): Transform`
- 指定した点への角度（ラジアン）を返す
  `pub def angleTo(point: Vec2.Vec2, t: Transform): Float64`
- 指定した点の方を向くように回転する
  `pub def lookAt(point: Vec2.Vec2, t: Transform): Transform`

## Transform3d — `engine/src/scene3d/Transform3d.flix`
- at = 形の原点を置く world の点・yaw / pitch / roll = 回す角（ラジアン）・pivot = 回す中心（形の座標）・scale = 軸ごとの倍率。
  `pub type alias Transform3d = { at = Vec3.Vec3, yaw = Float64, pitch = Float64, roll = Float64, pivot = Vec3.Vec3, scale = Vec3.Vec3 }`
- 回さず・等倍で at に置く。
  `pub def of(at: Vec3.Vec3): Transform3d`
- 形の座標 → world の行列。
  `pub def toMat4(t: Transform3d): Mat4.Mat4`
- 親の行列の下に子を置いた行列（親 × 子）。鎖 → 枠 → 蝋燭のように何段でも重ねられる。
  `pub def toWorld(parent: Mat4.Mat4, child: Transform3d): Mat4.Mat4`

## Triangulate — `engine/src/core/Triangulate.flix`
- 多角形を三角形に分割する。3頂点未満は空。凸なら n−2 枚（ファンと同じ枚数）。
  `pub def triangles(points: List[Vec2.Vec2]): List[(Vec2.Vec2, Vec2.Vec2, Vec2.Vec2)]`
- triangles の割り方を頂点の番号の列（3 つで三角形 1 枚）で返す。同じ座標の頂点は同じ番号になる
  `pub def indices(points: List[Vec2.Vec2]): Vector[Int32]`
- 列が頂点の数 n に合っているか（描く側が番号で頂点を引く前に見る）。
  `pub def fitsIndices(order: Vector[Int32], n: Int32): Bool`
- indices の列を頂点へ戻す（O(n)）。列が頂点の数に合わなければ triangles で割り直す（fail-open）。
  `pub def fromIndices(order: Vector[Int32], points: List[Vec2.Vec2]): List[(Vec2.Vec2, Vec2.Vec2, Vec2.Vec2)]`
- 符号付き面積（靴ひも公式）。正なら耳切りの前提の向き。
  `pub def signedArea(points: List[Vec2.Vec2]): Float64`

## Vec2 — `engine/src/core/Vec2.flix`
- `pub type alias Vec2 = {x = Float64, y = Float64}`
- (x, y) から Vec2 を作るリテラル短縮。`{x = …, y = …}` と同じ値だが、リスト内などで
  `pub def v2(x: Float64, y: Float64): Vec2`
- `pub def zero(): Vec2`
- `pub def one(): Vec2`
- `pub def up(): Vec2`
- `pub def down(): Vec2`
- `pub def left(): Vec2`
- `pub def right(): Vec2`
- `pub def add(a: Vec2, b: Vec2): Vec2`
- `pub def sub(a: Vec2, b: Vec2): Vec2`
- `pub def mul(v: Vec2, s: Float64): Vec2`
- `pub def div(v: Vec2, s: Float64): Vec2`
- `pub def neg(v: Vec2): Vec2`
- `pub def lengthSquared(v: Vec2): Float64`
- `pub def length(v: Vec2): Float64`
- `pub def distanceSquaredTo(a: Vec2, b: Vec2): Float64`
- `pub def distanceTo(a: Vec2, b: Vec2): Float64`
- `pub def normalized(v: Vec2): Vec2`
- `pub def dot(a: Vec2, b: Vec2): Float64`
- `pub def cross(a: Vec2, b: Vec2): Float64`
- 向き `n` の壁に `v` を映した向き（鏡写し。壁に沿う成分はそのまま、垂直成分だけ反転）。
  `pub def reflect(v: Vec2, n: Vec2): Vec2`
- 向き `n` の壁で `v` を跳ね返した向き（reflect の逆向き）。
  `pub def bounce(v: Vec2, n: Vec2): Vec2`
- `pub def angle(v: Vec2): Float64`
- `pub def angleTo(a: Vec2, b: Vec2): Float64`
- `pub def rotated(v: Vec2, phi: Float64): Vec2`
- `pub def directionTo(a: Vec2, b: Vec2): Vec2`
- `pub def clamp(v: Vec2, minV: Vec2, maxV: Vec2): Vec2`
- `pub def clampSymmetric(v: Vec2, halfExtents: Vec2): Vec2`
- `pub def moveToward(origin: Vec2, target: Vec2, delta: Float64): Vec2`
- `pub def lerp(a: Vec2, b: Vec2, t: Float64): Vec2`
- `pub def abs(v: Vec2): Vec2`
- `pub def sign(v: Vec2): Vec2`
- `pub def min(a: Vec2, b: Vec2): Vec2`
- `pub def max(a: Vec2, b: Vec2): Vec2`
- `pub def floor(v: Vec2): Vec2`
- `pub def ceil(v: Vec2): Vec2`
- `pub def round(v: Vec2): Vec2`
- `pub def isNormalized(v: Vec2): Bool`
- `pub def isZeroApprox(v: Vec2): Bool`
- `pub def limitLength(v: Vec2, maxLen: Float64): Vec2`
- `pub def projected(v: Vec2, onto: Vec2): Vec2`
- `pub def slide(v: Vec2, n: Vec2): Vec2`
- 楕円周上の点（radii は x/y の半径。t は 1 周 = 1.0・t = 0 が真上・時計回り =
  `pub def onEllipse(radii: Vec2, t: Float64): Vec2`

## Vec2i — `engine/src/core/Vec2i.flix`
- `pub def make(x: Int32, y: Int32): {x = Int32, y = Int32}`
- `pub def zero(): {x = Int32, y = Int32}`
- `pub def one(): {x = Int32, y = Int32}`
- `pub def up(): {x = Int32, y = Int32}`
- `pub def down(): {x = Int32, y = Int32}`
- `pub def left(): {x = Int32, y = Int32}`
- `pub def right(): {x = Int32, y = Int32}`
- `pub def add(a: {x = Int32, y = Int32}, b: {x = Int32, y = Int32}): {x = Int32, y = Int32}`
- `pub def sub(a: {x = Int32, y = Int32}, b: {x = Int32, y = Int32}): {x = Int32, y = Int32}`
- record の structural 同値比較
  `pub def eq(a: {x = Int32, y = Int32}, b: {x = Int32, y = Int32}): Bool`
- Int 座標 → Float64 座標
  `pub def toVec2(v: {x = Int32, y = Int32}): Vec2.Vec2`
- Float64 座標 → Int 座標 (floor 切り捨て)
  `pub def fromVec2Floor(v: Vec2.Vec2): {x = Int32, y = Int32}`

## Vec3 — `engine/src/scene3d/Vec3.flix`
- x = 東・y = 上・z = 北。
  `pub type alias Vec3 = { x = Float64, y = Float64, z = Float64 }`
- (x, y, z) から作る。リストの中などでレコードの型が決まらない所の注釈を消す。
  `pub def v3(x: Float64, y: Float64, z: Float64): Vec3`
- `pub def zero(): Vec3`
- `pub def one(): Vec3`
- `pub def add(a: Vec3, b: Vec3): Vec3`
- `pub def sub(a: Vec3, b: Vec3): Vec3`
- 長さを s 倍する。
  `pub def mul(v: Vec3, s: Float64): Vec3`
- `pub def dot(a: Vec3, b: Vec3): Float64`
- 外積。左手系では、外から見て時計回りの a → b → c について cross(b − a, c − a) が外を向く。
  `pub def cross(a: Vec3, b: Vec3): Vec3`
- `pub def length(v: Vec3): Float64`
- `pub def distanceSquared(a: Vec3, b: Vec3): Float64`
- 長さ 1 にした向き。長さ 0 の時は 0 のまま返す。
  `pub def normalized(v: Vec3): Vec3`
- v に垂直な、長さ 1 の向きを 1 つ。どれになるかは v だけで決まる。長さ 0 の時は 0 のまま返す。
  `pub def anyPerpendicular(v: Vec3): Vec3`

## Visual — `engine/src/render2d/Visual.flix`
- 既定の見た目（白で色変調なし・表示・重なり順 0）。
  `pub def default(): Visual`
- 色変調を取得する
  `pub def getColor(v: Visual): Color`
- 色変調を設定する
  `pub def setColor(color: Color, v: Visual): Visual`
- 可視性を取得する
  `pub def getVisible(v: Visual): Bool`
- 可視性を設定する
  `pub def setVisible(visible: Bool, v: Visual): Visual`
- 重なり順を取得する
  `pub def getZIndex(v: Visual): Int32`
- 重なり順を設定する
  `pub def setZIndex(zIndex: Int32, v: Visual): Visual`

## WebSocket — `engine/src/platform/WebSocket.flix`
- WebSocket 接続の状態。
  `pub enum State with Eq, ToString { case Connecting case Open case Closed }`
- 接続を識別する番号（connect が返す）。
  `pub type alias SocketId = Int32`
- 1 フレーム分の受信状態（純粋なゲーム更新へ渡す値）。
  `pub type alias NetInput = { state = State, incoming = List[Vector[Int8]] }`
- 純粋なゲーム更新からエンジン境界へ返す通信要求。
  `pub enum NetCommand with Eq { case Connect(String) case Send(Vector[Int8]) case Close }`
- バイナリ WebSocket クライアント通信の effect。
  `pub eff Client`
- 指定した ws:// または wss:// URL へ非同期に接続を開始し、接続 ID を返す。
  `pub eff Client { def connect(url: String): SocketId }`
- 接続の現在状態を返す。
  `pub eff Client { def state(id: SocketId): State }`
- バイナリメッセージを送信する（接続が開いていれば true）。
  `pub eff Client { def sendBytes(id: SocketId, data: Vector[Int8]): Bool }`
- 受信キューからバイナリメッセージを 1 件取り出す（無ければ None）。
  `pub eff Client { def pollBytes(id: SocketId): Option[Vector[Int8]] }`
- 接続を閉じる。
  `pub eff Client { def close(id: SocketId): Unit }`
- テスト用モックの結果（送られた URL と送信バイナリ列の履歴）。
  `pub type alias MockLog = { connectedUrls = List[String], sentMessages = List[(SocketId, Vector[Int8])], closedIds = List[SocketId] }`
- WebSocket.Client をインメモリのモックで受ける（実ソケットを開かずに決定論テストを行う用）。
  `pub def runMock(incoming: List[Vector[Int8]], f: Unit -> a \ ef): (a, MockLog) \ (ef - Client)`

## ZBand — `engine/src/core/ZBand.flix`
- 範囲 1 本の幅。範囲の中で使える z は 0..innerMax（幅 - 1）まで。
  `pub def width(): Int32`
- 範囲の中で使える z の上限。はみ出した z は clamp する（wrap しない —
  `pub def innerMax(): Int32`
- HUD の範囲の底。withHudView の絵は composeScene がここへ持ち上げる。
  `pub def hudBase(): Int32`
- 読み込み中の表示の範囲の底（ブラウザ版で App が届いていない物を待つ間の輪と、押した点からの波紋）。
  `pub def loadingBase(): Int32`
- staticGroup を先に作る間の黒（App.withAutoPreload3d の Cover）の z。HUD の範囲より手前・待ちの表示より奥。
  `pub def autoPreloadCover(): Int32`
- エンジンデバッグの範囲の底（fps・矩形注釈・トースト・スクラブ表示）。
  `pub def debugBase(): Int32`
- hud の z を HUD の範囲へ持ち上げる（範囲内は 0..innerMax に clamp）。
  `pub def liftHud(z: Int32): Int32`
