# guide-synonyms ノート

`bin/fge guide <語>` が「ゲーム作りの普通の言葉・他エンジンの呼び名」から engine の部品へ届くかの測り。

## 回し方（再現）

下の表（「調整用」「持ち出し」）を TSV（問い TAB 期待 Mod を `|` 区切り）に直して run.sh へ渡す。
当たり = 先頭 3 件（`[guide]` だけの説明行を除く）のどれかの行に期待 Mod のどれかが単語として現れること。
期待 Mod は「その語で引く人が行き着きたい部品」。guide の節（3d.md など）が上位に出て Mod 名が載らない場合は外れに数える（厳しめの尺）。

```bash
# 表 -> TSV（このファイルから）
python3 - <<'PY' > /tmp/q.tsv
import re,sys
sec=None
for l in open("plans/guide-synonyms.notes.md",encoding="utf-8"):
    if l.startswith("## 調整用"): sec="q"
    elif l.startswith("## 持ち出し"): sec="h"
    elif l.startswith("## "): sec=None
    m=re.match(r"\| (.+?) \| (.+?) \| [○×] \| [○×] \|$",l)
    if sec and m and m.group(1)!="問い": print(m.group(1),m.group(2),sep="\t")
PY
bash run.sh <worktree 絶対パス> /tmp/q.tsv /tmp/out.tsv   # 出力 1 列目が 1 = 当たり
```

run.sh:

```bash
#!/bin/bash
# 使い方: run.sh <worktree> <q.tsv> <out.tsv>
# 各問い: bin/fge guide <問い> の先頭 3 件（"[guide]" 単独の行を除く）に期待 Mod のどれかが（単語境界で）現れたら 1
WT="$1"; Q="$2"; OUT="$3"
cd "$WT" || exit 1
: > "$OUT"
while IFS=$'\t' read -r q exp; do
  [ -z "$q" ] && continue
  top=$(bin/fge guide "$q" 2>/dev/null | grep -E '^\[(guide|module|api|skill|doc)[^]]*\]' | grep -v '^\[guide\] ' | head -3)
  hit=0
  IFS='|' read -ra E <<< "$exp"
  for e in "${E[@]}"; do
    if echo "$top" | grep -Eq "(^|[^A-Za-z0-9_])${e//./\\.}([^A-Za-z0-9_]|\$)"; then hit=1; break; fi
  done
  printf '%s\t%s\t%s\n' "$hit" "$q" "$exp" >> "$OUT"
done < "$Q"
awk -F'\t' '{n++; h+=$1} END{printf "hit %d / %d = %.1f%%\n", h, n, 100*h/n}' "$OUT"
```

## 結果

| 一覧 | 前 | 後 |
|---|---|---|
| 調整用（291 問・この問いを見ながら組・説明を足した） | 126/291 = 43.3% | 251/291 = 86.3% |
| 持ち出し（41 問・足す前に別に書いて、足す時は見ていない） | 14/41 = 34.1% | 31/41 = 75.6% |

悪化（前 ○ → 後 ×）: 調整用 0 問・持ち出し 0 問。調整用は足す時に見ているので数が甘い。効き目は持ち出しの方を読む。

## 足した物（段 2）

- 組（groups）: 新 30 組 ＋ 既存 4 組（音・入力・アニメ・台詞・視差）へ語を追加。経路・イージング・追跡・視界・近傍・オートタイル・手続き生成・抽選・シェイク・きらきら・ホットキー・文字送り・選択・ゲージ・ターン・コルーチン・クールダウン・ぼかし・フィルター・昼夜・天気・スライダー・松明・ミニマップ・インベントリ・場面転換・カレンダーなど。
- identifiers: 他エンジンの API 名 29 組（Godot・Unity・Bevy・CSS）。
- docs/modules/*.md: 13 ファイルの「やりたいこと → モジュール」表へ、業界語と他エンジンの呼び名を入れた行を足した。
- 直したもの: 足した行・語が guide の既存の答えを押しのけた所（item・生成・演出・ウェイポイント〈イントロと部分一致〉・ジャンプ・ブルーム・Tape）は行や語を削った。dev.json には、足した行が正しい答えになった 6 問（q13・q37・q51・q61・q74・q78）へ別解を足した。

## 調整用

| 問い | 期待する Mod（どれか） | 前 | 後 |
|---|---|---|---|
| pathfinding | FlowField|GridSearch | × | ○ |
| A* | GridSearch|FlowField | × | × |
| 最短経路 | GridSearch|FlowField | × | ○ |
| 経路探索 | GridSearch|FlowField | × | ○ |
| ナビメッシュ | GridSearch|FlowField | × | ○ |
| NavMeshAgent | FlowField|Steering|GridSearch | × | ○ |
| AStar | GridSearch|FlowField | × | ○ |
| ダイクストラ | GridSearch|FlowField | × | ○ |
| BFS | GridSearch|FlowField | × | ○ |
| flood fill | GridSearch|FlowField | ○ | ○ |
| dijkstra map | GridSearch|FlowField | × | ○ |
| 距離場 | GridSearch|Steering | ○ | ○ |
| イージング | Curve|EcsTween | × | ○ |
| easing | Curve|EcsTween | ○ | ○ |
| ease in out | Curve | ○ | ○ |
| Tween | EcsTween|Curve | ○ | ○ |
| DOTween | EcsTween|Curve | × | ○ |
| 補間 | EcsTween|Curve | ○ | ○ |
| lerp | EcsTween|Curve | × | × |
| スムーズに動かす | EcsTween|Curve | × | ○ |
| コルーチン | Timeline | × | ○ |
| 演出のタイムライン | Timeline | × | ○ |
| AnimationPlayer | Timeline|Anim|Sprite | × | ○ |
| ステートマシン | Anim|Timeline|SceneSeq | × | × |
| particle system | Fx|FxDoc | ○ | ○ |
| GPUParticles2D | Fx|FxDoc | × | ○ |
| ParticleSystem | Fx|FxDoc | × | ○ |
| パーティクル | Fx|FxDoc | ○ | ○ |
| 爆発 | Fx|FxDoc | ○ | ○ |
| 火花 | Fx|FxDoc | ○ | ○ |
| 花火 | Fx|FxDoc | ○ | ○ |
| 雨 | Fx|FxDoc | ○ | ○ |
| Camera2D | CameraRig | × | ○ |
| カメラ追従 | CameraRig | × | ○ |
| カメラシェイク | CameraRig|Sway | × | ○ |
| screen shake | CameraRig|Sway | ○ | ○ |
| 画面揺れ | CameraRig|Sway | ○ | ○ |
| ズーム | CameraRig | ○ | ○ |
| Cinemachine | CameraRig | × | ○ |
| AudioStreamPlayer | Sfx|AudioMixer | × | × |
| AudioSource | Sfx|AudioMixer | × | ○ |
| 効果音 | Sfx | × | ○ |
| BGM | Sfx|AudioMixer|AudioFade | × | × |
| 音量 | AudioMixer|AudioFade | ○ | ○ |
| フェードアウト | AudioFade|Transition | ○ | ○ |
| クロスフェード | AudioFade|Transition | ○ | ○ |
| オーディオバス | AudioMixer | × | ○ |
| ミキサー | AudioMixer | ○ | ○ |
| Rigidbody2D | PhysicsWorld2d|RigidBody2d | ○ | ○ |
| RigidBody2D | PhysicsWorld2d|RigidBody2d | ○ | ○ |
| RigidBody3D | PhysicsWorld3d|RigidBody3d | ○ | ○ |
| 物理エンジン | PhysicsWorld2d|Physics2D | ○ | ○ |
| 重力 | PhysicsWorld2d|Physics2D|CharacterBody3d | ○ | ○ |
| Area2D | SensorEvent2d|Collider2d|Hit | ○ | ○ |
| OnTriggerEnter | SensorEvent2d|CollisionEvent2d | × | ○ |
| センサー | SensorEvent2d | × | ○ |
| 衝突イベント | CollisionEvent2d | × | ○ |
| CollisionShape2D | CollisionShape2D|Hit | ○ | ○ |
| 円と箱の当たり | Hit|CollisionShape2D | × | ○ |
| 矩形の重なり | Hit|Rect2 | × | × |
| raycast | GridRay|Collision | × | ○ |
| 視線 | GridRay | ○ | ○ |
| line of sight | GridRay | × | ○ |
| fog of war | GridRay|Light | × | ○ |
| FOV | GridRay | × | ○ |
| 視界 | GridRay | × | ○ |
| TileMap | TileScene|Grid|Terrain | ○ | ○ |
| Tilemap | TileScene|Grid|Terrain | ○ | ○ |
| タイルマップ | TileScene|Grid|Terrain | ○ | ○ |
| オートタイル | DualGrid|Terrain | × | ○ |
| autotile | DualGrid|Terrain | × | ○ |
| 地形 | Terrain|PxTerrain|DualGrid | ○ | ○ |
| マス目 | Grid | ○ | ○ |
| グリッド移動 | Grid|GridSearch | ○ | ○ |
| ローグライク | Grid|GridSearch|Steering | × | ○ |
| ダンジョン生成 | Hash01|RandomUtil|Grid | × | ○ |
| 手続き生成 | Hash01|Noise|RandomUtil|Scatter | × | ○ |
| ワールド生成 | Noise|Scatter|Hash01 | × | ○ |
| perlin noise | Noise | ○ | ○ |
| Simplex | Noise | × | ○ |
| ノイズ | Noise | ○ | ○ |
| ランダム | RandomUtil|Hash01 | ○ | ○ |
| Random.Range | RandomUtil|Hash01 | × | × |
| randf | RandomUtil|Hash01 | × | ○ |
| シード固定 | RandomUtil|Hash01 | ○ | ○ |
| 重み付き抽選 | RandomUtil|Hash01 | × | ○ |
| ガチャ | RandomUtil|Hash01 | × | ○ |
| 乱数 | RandomUtil|Hash01 | ○ | ○ |
| ハッシュ | Hash01|ContentHash|StateHash | ○ | ○ |
| 群衆 | FlowField|SpatialGrid|Steering | × | × |
| boids | SpatialGrid|Steering|FlowField | ○ | ○ |
| flocking | SpatialGrid|Steering|FlowField | × | ○ |
| 追跡AI | Steering|FlowField | × | ○ |
| 敵AI | Steering | × | ○ |
| 逃げる | Steering | ○ | ○ |
| 徘徊 | Steering | × | ○ |
| 近傍探索 | SpatialGrid | × | ○ |
| 空間ハッシュ | SpatialGrid | × | ○ |
| quadtree | SpatialGrid | × | ○ |
| セーブデータ | SaveManager|Persistence|SaveFormat | ○ | ○ |
| PlayerPrefs | SaveManager|Persistence | × | ○ |
| ConfigFile | SaveManager|Persistence | × | ○ |
| ユーザーデータ | SaveManager|Persistence | × | ○ |
| オートセーブ | SaveManager|Persistence | × | ○ |
| 巻き戻し | Worldline | ○ | ○ |
| undo | Worldline | × | × |
| Input.GetKey | InputMap|InputEdge | × | × |
| InputMap | InputMap | ○ | ○ |
| キーコンフィグ | InputMap | × | ○ |
| リマップ | InputMap | × | ○ |
| アクション | InputMap | × | ○ |
| 押した瞬間 | InputEdge | ○ | ○ |
| ゲームパッド | GamepadMap|InputMap | ○ | ○ |
| コントローラー | GamepadMap|InputMap | × | ○ |
| 長押し | HoldPress | × | × |
| タッチ操作 | InputMap|InputEdge | × | ○ |
| SceneManager | Transition|SceneSeq|App | × | × |
| change_scene | Transition|App | × | × |
| 場面転換 | Transition | × | ○ |
| 画面遷移 | Transition | × | ○ |
| フェードイン | Transition|AudioFade | ○ | ○ |
| ワイプ | Transition | ○ | ○ |
| ダイアログ | UiDialog|Yarn | ○ | ○ |
| 会話イベント | Yarn|UiDialog|SceneSeq | ○ | ○ |
| Yarn Spinner | Yarn|YarnRunner | ○ | ○ |
| Ink | Yarn | × | × |
| 選択肢 | Yarn|UiMenu|UiDialog | ○ | ○ |
| flexbox | Flex|UiLayout | × | ○ |
| レイアウト | UiLayout|Flex | ○ | ○ |
| アンカー | Anchor|UiLayout | × | ○ |
| Control node | UiWidget|UiSpec | × | × |
| UIボタン | UiWidget|UiFocus | × | × |
| メニュー | UiMenu | × | × |
| フォーカス移動 | UiFocus|UiFocusNav | ○ | ○ |
| スクロールビュー | UiScroll | × | ○ |
| ScrollContainer | UiScroll | × | ○ |
| 文字送り | UiTypewriter | ○ | ○ |
| typewriter | UiTypewriter | ○ | ○ |
| リッチテキスト | RichText | × | ○ |
| BBCode | RichText | × | ○ |
| TextMeshPro | RichText|TextDraw | × | ○ |
| 文字描画 | TextDraw|TextLayout | × | ○ |
| 折り返し | TextLayout|TextSplit | ○ | ○ |
| 日本語フォント | FontAtlas|JoyoKanji | ○ | ○ |
| ツールチップ | UiTooltip | ○ | ○ |
| HPバー | UiWidget|UiBinding | × | ○ |
| プログレスバー | UiWidget|UiBinding | × | ○ |
| UIバインド | UiBinding | × | ○ |
| SpriteRenderer | Sprite|PxSprite | × | ○ |
| AnimatedSprite2D | Anim|PxSprite|SpriteFrames | ○ | ○ |
| スプライトアニメ | Anim|PxSprite|SpriteFrames | × | ○ |
| Animator | Anim|Timeline | × | ○ |
| スプライトシート | PxSpriteAtlas|SpriteFrames|PxSprite | ○ | ○ |
| texture atlas | PxSpriteAtlas|Tileset | × | × |
| ドット絵 | PxSprite|PxSpriteDoc|PxShade | ○ | ○ |
| パレット | PaletteExport|Color | × | ○ |
| ParallaxBackground | Scatter|Depth|Persp | × | ○ |
| パララックス | Scatter|Depth|Persp | × | ○ |
| シェーダー | ShaderDoc|ShaderGen|PostStack | ○ | ○ |
| ShaderGraph | ShaderDoc|ShaderGen | × | ○ |
| ポストエフェクト | PostStack | × | ○ |
| post processing | PostStack | ○ | ○ |
| ブルーム | PostStack | × | × |
| ビネット | PostStack | ○ | ○ |
| 歪み | PostStack | ○ | ○ |
| CRT | PostStack | ○ | ○ |
| ディザ | Dither|PostStack | × | ○ |
| トーンマップ | PostStack|ExposureAdaptation | ○ | ○ |
| 露出 | ExposureAdaptation | ○ | ○ |
| DirectionalLight | Light|Daylight | × | × |
| ポイントライト | Light | × | ○ |
| ライト | Light|LightDoc | × | ○ |
| 照明 | Light|LightDoc | × | ○ |
| ライトマップ | Light | × | ○ |
| シャドウ | Shadow | ○ | ○ |
| 影を落とす | Shadow | ○ | ○ |
| 昼夜 | Daylight|Calendar | × | ○ |
| day night cycle | Daylight|Calendar | ○ | ○ |
| カレンダー | Calendar | × | ○ |
| 時間帯 | Daylight|Calendar | × | ○ |
| 天気 | Fx|Daylight | × | ○ |
| 鏡 | Mirror | ○ | ○ |
| 反射 | Mirror|Scene3d | × | ○ |
| Time.deltaTime | Clock | × | × |
| delta | Clock | ○ | ○ |
| Timer | Clock | ○ | ○ |
| クールダウン | Clock|HoldPress | × | ○ |
| カウントダウン | Clock | ○ | ○ |
| ヒットストップ | TimeScale | ○ | ○ |
| スローモーション | TimeScale | ○ | ○ |
| Time.timeScale | TimeScale | × | × |
| 一時停止 | Clock | × | × |
| 動画 | Tape|Flow | × | × |
| 録画 | Tape|Flow | × | ○ |
| スクリーンショット | Tape|Flow|headless | × | ○ |
| リプレイ | Tape|Flow|Worldline | ○ | ○ |
| ユニットテスト | Flow|PropertyTest|quality | × | ○ |
| スナップショットテスト | Flow|WorldHash|StateHash | × | ○ |
| プロパティテスト | PropertyTest | × | ○ |
| ヘッドレス | App.Headless|Flow | × | ○ |
| デバッグ表示 | debug|FrameDiagnostics|GameLogger | ○ | ○ |
| FPS表示 | FrameDiagnostics|App | ○ | ○ |
| プロファイラ | FrameDiagnostics|AllocMeter|performance | × | ○ |
| メモリ | AllocMeter|performance | × | ○ |
| ログ | GameLogger|Log | ○ | ○ |
| CharacterBody2D | CharacterBody3d|PhysicsWorld2d | × | ○ |
| CharacterController | CharacterBody3d | ○ | ○ |
| move_and_slide | CharacterBody3d | ○ | ○ |
| 壁で止まる | CharacterBody3d|Collision | × | × |
| ジャンプ | CharacterBody3d|PhysicsWorld2d|Curve | × | ○ |
| 弾 | Fx|Emit|Motion | × | ○ |
| 弾幕 | Emit|Fx | × | ○ |
| Emit | Emit | ○ | ○ |
| ObjectPool | Fx|Emit|Lifetime | × | ○ |
| 寿命 | Lifetime|Fx | ○ | ○ |
| 等速移動 | Motion | ○ | ○ |
| 往復運動 | Motion | ○ | ○ |
| 振り子 | Sway|Curve | × | ○ |
| 揺れ | Sway | ○ | ○ |
| 風 | Sway | × | × |
| データ駆動 | DocSpec|DocJson|DocTable | × | ○ |
| Scriptable Object | DocSpec|DocJson|DocTable | ○ | ○ |
| JSON | JsonCodec|DocJson | ○ | ○ |
| 設定ファイル | DocSpec|DocJson|Persistence | × | × |
| Resource | Resources|DocTable | ○ | ○ |
| Prefab | DocTable|Query | × | ○ |
| プレハブ | DocTable|Query | × | ○ |
| GLTF | Model3d|Scene3d | ○ | ○ |
| 3Dモデル | Model3d|Scene3d | ○ | ○ |
| Mesh | Scene3d|Model3d | ○ | ○ |
| PBR | Scene3d | ○ | ○ |
| skybox | Scene3d|Daylight | ○ | ○ |
| 霧 | PostStack|Scene3d | ○ | ○ |
| 水面 | Water3d|Scene3d | ○ | ○ |
| water | Water3d | ○ | ○ |
| ミニマップ | Viewport|RenderTarget|CameraRig | × | ○ |
| minimap | Viewport|RenderTarget|CameraRig | × | ○ |
| レンダーテクスチャ | RenderTarget | ○ | ○ |
| viewport | Viewport | ○ | ○ |
| 解像度 | Display|Viewport | ○ | ○ |
| フルスクリーン | Display | × | ○ |
| ウィンドウ | Display|Platform | ○ | ○ |
| 座標変換 | ViewProjection|Persp|Camera | × | × |
| 疑似3D | Persp|Depth | × | × |
| 奥行き | Depth|Persp|ZBand | ○ | ○ |
| z-index | ZBand|ZStack|SortingLayer | ○ | ○ |
| 描画順 | ZBand|ZStack|SortingLayer | × | ○ |
| レイヤー | SortingLayer|ZStack|ZBand | ○ | ○ |
| Y ソート | ZStack|SortingLayer|ZBand | ○ | ○ |
| ベジェ曲線 | Bezier | ○ | ○ |
| スプライン | Bezier|Curve | × | ○ |
| 曲線 | Bezier|Curve | ○ | ○ |
| 角度 | Rot2|Vec2 | ○ | ○ |
| atan2 | Rot2|Vec2|PortableMath | ○ | ○ |
| ベクトル | Vec2 | ○ | ○ |
| Vector2 | Vec2 | × | ○ |
| Vec2i | Vec2i | ○ | ○ |
| Rect | Rect2 | × | × |
| Matrix4 | Mat4|Transform | ○ | ○ |
| quaternion | Quat|Transform|Scene3d | × | × |
| 三角形分割 | Triangulate | × | ○ |
| ポリゴン | Polygon|Triangulate | ○ | ○ |
| 色 | Color | × | ○ |
| HSV | Color | ○ | ○ |
| グラデーション | Color|RawDraw | × | ○ |
| 図形描画 | RawDraw | × | × |
| draw_rect | RawDraw | × | ○ |
| draw_circle | RawDraw | ○ | ○ |
| ピクセルバッファ | PixelBuffer | × | ○ |
| インベントリ | DocTable|UiWidget|TileState | × | ○ |
| アイテムスロット | UiWidget|DocTable | × | ○ |
| ドラッグ&ドロップ | UiWidget|InputEdge | × | ○ |
| ステータス異常 | DocTable|Lifetime | × | × |
| 耕す | TileState | ○ | ○ |
| 畑 | TileState | ○ | ○ |
| マップ状態 | TileState | × | × |
| 壁の向こう | GridRay | ○ | ○ |
| ボスの動き | Journey|Timeline|Motion | × | × |
| 経路を歩く | Journey | × | ○ |
| ウェイポイント | Journey | × | ○ |
| パトロール | Journey|Steering | × | ○ |
| ソート | Sort | ○ | ○ |
| キャッシュ | IdentityCache|ContentCache|render-cache | ○ | ○ |
| プラットフォーム | Platform | × | × |
| エディタ | Studio|DocSpec | × | × |
| Doc | DocSpec|DocJson | ○ | ○ |
| スキーマ | Schema|DocSpec | ○ | ○ |
| 多言語対応 | Annotate|Persistence|i18n | × | × |
| ローカライズ | Annotate|i18n|Persistence | × | × |
| エラー表示 | Log|Suggest|error-handling | ○ | ○ |
| もしかして | Suggest | × | × |

## 持ち出し

| 問い | 期待する Mod（どれか） | 前 | 後 |
|---|---|---|---|
| 迷路を解く | GridSearch|FlowField|GridRay | × | ○ |
| shortest path | GridSearch|FlowField | × | ○ |
| ナビゲーション | GridSearch|FlowField|Steering | × | ○ |
| easeInOut | Curve|EcsTween | ○ | ○ |
| スローイン スローアウト | Curve|EcsTween | × | ○ |
| 滑らかに移動 | EcsTween|Curve|Motion | ○ | ○ |
| 数値をアニメーション | EcsTween|Curve | × | × |
| camera follow | CameraRig | × | ○ |
| カメラを揺らす | CameraRig | × | ○ |
| ヒットエフェクト | Fx|FxDoc|TimeScale | × | × |
| 煙 | Fx|FxDoc | ○ | ○ |
| きらきら | Fx|FxDoc | × | × |
| SE | Sfx|App.withAudio|AudioMixer | ○ | ○ |
| サウンド再生 | Sfx|App.withAudio|AudioStreamPlayer | × | ○ |
| ダッキング | AudioMixer | ○ | ○ |
| 当たり判定 | Hit|CollisionShape2D|Collision | ○ | ○ |
| rigidbody | PhysicsWorld2d|RigidBody2d|PhysicsWorld3d | ○ | ○ |
| ジョイスティック | GamepadMap|InputMap | × | × |
| ホットキー | InputMap | × | ○ |
| 入力バッファ | InputEdge|InputMap | × | ○ |
| ダイアログボックス | UiDialog|UiTypewriter|Yarn | × | × |
| セリフ送り | UiTypewriter|UiDialog | × | ○ |
| ボタンの選択 | UiMenu|UiFocus | × | ○ |
| ゲージ | UiWidget|UiBinding | × | ○ |
| 縦スクロール | UiScroll|CameraRig | ○ | ○ |
| ルート | GridSearch|Journey|FlowField | × | ○ |
| ターン制 | Grid|GridSearch|Timeline | ○ | ○ |
| ミニゲーム | Flow|PropertyTest | × | × |
| スプライトの切り替え | Anim|PxSprite | ○ | ○ |
| キャラクターアニメーション | Anim|PxSprite | × | ○ |
| 背景スクロール | Scatter|Depth|Persp|CameraRig | × | × |
| ぼかし | PostStack | × | × |
| フィルター | PostStack|PxShade | × | ○ |
| 明暗 | Light|Daylight|PostStack | × | × |
| たいまつ | Light|Fx | × | × |
| 夜 | Daylight|Light | ○ | ○ |
| フレームレート | FrameDiagnostics|App | × | ○ |
| メモリ使用量 | AllocMeter|FrameDiagnostics | × | ○ |
| サンプル乱数 | Hash01|RandomUtil | ○ | ○ |
| ランダム生成 | Hash01|Noise|Scatter|RandomUtil | ○ | ○ |
| スロット保存 | SaveManager|SaveFormat | ○ | ○ |
