# 足並みをそろえた切り替え・移動つきのクリップ・実測データの取り込み

元の実装は `~/flix-games/gait-gallery`（`src/Walker.flix`・`src/Styles.flix`・`tools/motion/*.py`）。
人の承認は**設計案とレビューまで**（2026-12-25）。実装は、この案への承認を別に取ってから始める。

## なぜ

今のエンジンにあるのは、クリップの再生（`AnimationClip3d.sample`）と、2 つの姿勢の混合（`Pose3d.blend`）まで。足りない物は 3 つ。

1. **足並み**: 歩きと走りを同じ割合の時刻で混ぜると、片方は左足・もう片方は右足が着いていて、足が床を滑る。
2. **移動**: 前転や踏み込みは、動きそのものが体を運ぶ。gait-gallery は道のりを別の JSON に書き、ゲームが自分で補間している。
3. **取り込み**: 実測データ（BVH）を自分の体へ写す道具が無い。gait-gallery の Python は骨の名前が決め打ちで、numpy が要る。

`gait-motion` プラグインは歩行を計算で作る物で、データの再生はしない。1・2 はどちらの動きにも使える土台で、置き換えではない。

### gait-gallery の実装をそのまま移さない理由

- **速さと歩調を別々に平均している。** 混ぜた姿勢の 1 区間の長さは `Σ w·L`、かかる時間は `Σ w·T` なので、正しい速さは `Σ w·L / Σ w·T`。今の `Σ w·(L/T)` とは違い、歩きと走りの途中でだけ足が滑る（余分な滑りの中央 0.012・最大 0.08 m/秒）。
- **位相を一定の速さで進めている。** 印の間の長さが違うクリップは、混ぜなくても再生の速さが揺れる（最大 / 最小の中央 1.04・`Skip_FW` で 3.21）。
- **印が左足だけ。** 右足の着く時刻は、混ぜる相手とそろわない。

## A-1. `SyncTrack`（新しい mod・engine/scene3d）

クリップの中の「そろえたい時刻」の列。Unreal の Sync Marker に当たる。

用語: **ループ** = クリップ 1 回ぶん。**サイクル** = 同じ並びのくり返し 1 つ（2 本足なら左右 1 歩ずつ）。1 ループに 1 つ以上のサイクルが入る。

```flix
pub mod SyncTrack {
    pub type alias SyncTrack   // 閉じた型
    pub type alias SyncGroup   // 閉じた型。並びのそろった物だけ

    /// duration = ループの長さ（秒。AnimationClip3d.duration(clip) を渡す）。markers = (名前, 秒) の列。秒は増える順・0 以上 duration 未満。
    /// first = 位相の整数に置く印の名前。cycles = 1 ループに入るサイクルの数。
    pub def make(spec: { duration = Float64, cycles = Int32, first = String, markers = List[(String, Float64)] }): Result[String, SyncTrack]

    /// 混ぜるクリップの組。1 サイクルの中の名前の並びが全部同じでなければ Err（違う並びを書く）。
    pub def group(tracks: List[SyncTrack]): Result[String, SyncGroup]

    /// weights の割合で混ぜた時の、dt 秒後の位相。weights は group に渡した順。
    pub def advance(g: SyncGroup, weights: List[Float64], dt: Float64, phase: Float64): Float64

    /// 位相 phase から next までの、クリップの時刻の組 (t0, t1)。t0 は 0 以上 duration 未満。
    /// t1 は折り返さない（ループの終わりをまたげば duration を超える）。姿勢は t1 を loop = true で引く。
    pub def timeSpanAt(t: SyncTrack, phase: Float64, next: Float64): (Float64, Float64)

    /// 印 name の位相（0 以上 1 未満）。同じ名前が 2 つあれば前の物。
    pub def phaseOf(t: SyncTrack, name: String): Option[Float64]
}
```

- **位相**: 整数 = `first` の印。1 サイクルに m 個あれば j 個目は `k + j/m`。間は時刻でまっすぐつなぐ。
- **`first` を名前で指す。** 実測の歩き・走りの半分は右足の印から始まる。早い物を位相 0 にすると、歩きと走りの組の 4 割で左右が逆に混ざる。`make` が `first` の所まで並びを回し、終わりをまたぐ分は中で `+ duration` する。
- **advance**: 区間（印から次の印）ごとに、混ぜた長さ `D = Σ w·T_i / Σ w` をかけて進む。境目をまたげば残りの dt を次の区間で使う。
  1 本だけなら元のクリップと同じ速さで再生され、dt を分けても同じ位相になる（丸めを除く）。サイクルの数が違うクリップも混ぜられる。
- `make` が `Err`: duration が 0 以下か有限でない・印が空・増える順でない・範囲の外・印の数が cycles の倍数でない・サイクルごとの並びが違う・`first` が 1 サイクルにちょうど 1 つでない・印どうしが 0.001 秒より近い。
- 同じ足が 1 サイクルに 2 回着く動きは、`left`・`left2` のように名前を分ける。同じ名前が 2 つあると、切り出した位置で始まりが変わる。
- `timeSpanAt` で `next < phase`（位相を戻した時）は `(t0, t0)`。
- `advance` の端: dt は 0〜1 秒に収める（NaN は 0）。負・NaN・無限大の重みは 0（NaN が位相に入ると State に残り続ける）。重みの和が 0 なら、組の最初のクリップだけで進める（止めると足が固まったまま滑る）。重みの数が組と違うのは書き間違いなので、足りない分は 0・余りは捨てると doc に書き、テストで固定する。
- 並びのそろわない動き（スキップ・片足跳び・左右不規則）は `group` が断る。100STYLE 100 種の歩きと走りを、左足の印を始まりにして数えると 94 種が組になる。断られるのは Morris・Rushed・Skip・StartStop と、右足だけで跳ぶ RightHop（`first = "right"` なら組になる）、左足が 2 回着く TogetherStep（名前を分ければ組になる）。断られた時は、ゲームが 1 本ずつの組で進め、姿勢だけを混ぜる（足は少し滑る）。
- 四足は印 4 個。足の順が同じ歩法どうしだけが組になる（常歩と速歩は組にならない）。
- 立ちには SyncTrack が要らない。

## A-2. `RootMotion`（新しい mod・engine/scene3d）

クリップが体を運ぶ道のり。Unity・Unreal の Root Motion。**床の上の移動と yaw だけ**を持つ。高さは姿勢に残す（`CharacterBody3d.moveAndSlide` は motion の y を使わないので、抜くと跳ぶ高さが消える）。

```flix
pub mod RootMotion {
    pub type alias RootMotion  // 閉じた型

    /// 移動の差。区間の始めに向いていた方から見て、side = 右（m）・forward = 前（m）・yaw = 向きの変化（ラジアン）。
    pub type alias Delta = { side = Float64, forward = Float64, yaw = Float64 }

    /// keys はクリップの始めの向きから見た位置と向き。time は増える順。yaw は折り返さず続きの値。
    pub def make(spec: { duration = Float64, keys = Vector[{ time = Float64, side = Float64, forward = Float64, yaw = Float64 }] }): Result[String, RootMotion]

    /// 時刻 t0 から t1（t1 ≥ t0）までの移動。loop が真なら、終わりをまたいだ分も何ループでも続けて数える。
    pub def between(m: RootMotion, t0: Float64, t1: Float64, loop: Bool): Delta

    pub def zero(): Delta
    /// first で動いた後に second で動いた移動。
    pub def compose(first: Delta, second: Delta): Delta
    pub def blend(a: Delta, b: Delta, t: Float64): Delta
    /// 体の大きさを変えた時の移動（長さだけを k 倍。yaw はそのまま）。
    pub def scaled(k: Float64, d: Delta): Delta
    /// 向き heading の体が delta だけ動く、ワールドの移動（y は 0）。
    pub def worldOffset(heading: Float64, d: Delta): Vec3.Vec3
}
```

- 差を**区間の始めの向き**で測るので、動作の途中でゲームが体の向きを変えても、その向きへ続きの移動が出る。gait-gallery の `heading − actTurn` と同じ結果で、始めの向きを覚えて引き直す手間が要らない。
- `between(a, c) = compose(between(a, b), between(b, c))`。コマの刻みで移動が変わらない。**`blend` は刻みで少し変わる**（曲がる道とまっすぐを混ぜる時。doc に書く）。
- heading の約束は `third-person` と同じ（0 = +Z・+X が π/2）。右は `(cos h, −sin h)`。
- `t1 < t0`・有限でない時刻は `zero`。loop が偽なら範囲の外は端で止まる。
- 最後の time が duration を超えていても、0.001 秒以内なら duration に丸める。glb の時刻は float32 で、`extras` の数は倍精度なので、同じ長さでも食い違う（gait-gallery では 300 本のうち 132 本）。`SyncTrack` の印は丸めない（duration ちょうどの印は次のループの 0 秒と同じ点なので `Err`。書く道具が 0 秒にする）。
- `make` が `Err`: duration が 0 以下・keys が空・増える順でない・最後の time が duration を 0.001 秒より多く超える・有限でない値。duration は姿勢のクリップの長さを渡す（根が止まっていてキーが 1 個でも周期がずれない）。
- **ジョイントから抜き出す口は入れない。** 手元の動き入りの glb は、根のジョイントが全部腰だった（傾きと揺れを含む）。どこまでを移動と見るかは動きごとに違うので、取り込みの道具（C）が分けて書く。

### 使い方（doc とテストに同じ物を 1 本）

```flix
let phase1 = SyncTrack.advance(gait, (1.0 - k) :: k :: Nil, dt, phase);
let (w0, w1) = SyncTrack.timeSpanAt(walkSync, phase, phase1);
let (r0, r1) = SyncTrack.timeSpanAt(runSync, phase, phase1);
let moved = RootMotion.blend(RootMotion.between(walkRoot, w0, w1, true), RootMotion.between(runRoot, r0, r1, true), k);
let pose = Pose3d.blend(AnimationClip3d.sample(skin, walkClip, w1, true), AnimationClip3d.sample(skin, runClip, r1, true), k);
let offset = RootMotion.worldOffset(heading, moved);   // dt で割れば体へ渡す速さ
```

- 立ちとの混合は `RootMotion.blend(RootMotion.zero(), moved, moving)`。
- 止まり切ったら位相を `phaseOf(walkSync, "left")` などへ戻す。回避から歩きへ戻る時も、動作の最後に着いている足の位相から始める。
- 体を動かすのはゲーム。壁に当たれば体だけが止まる。

## B. glb に同梱する

```jsonc
"animations": [{ "name": "Old_Walk", "extras": { "fgeMotion": {
   "version": 1, "sync": { "cycles": 2, "first": "left", "markers": [["left", 0.21], ["right", 0.78], …] },
   "root": [[0.0, 0.0, 0.0, 0.0], …] } } }]          // 秒・x・z・yaw（glTF の右手系）
```

- 動きと別のファイルにすると片方だけ古くなるので、クリップの `extras` に入れる。`asset.extras.fgeShape`（`fge shape`）と同じ流儀。
- 読む側: `Model3d` に `motions = Map[String, ClipMotion]`（`{ sync = Option[SyncTrack], root = Option[RootMotion] }`）を足す。`AnimationClip3d` は変えない。左右の反転（x と yaw の符号）はメッシュと同じ所で直す。
- ブラウザの Worker は `Gltf.Internal.Codec` で渡すので、そこにも足して `formatVersion` を上げる。漏れるとブラウザ版だけ移動が消える。
- 長さは書かず、クリップの長さを使う。同じ名前のクリップが 2 つあれば、`clips` と同じく後ろの物。
- 知らない `version` は `Err`（「エンジンを上げる」と書く）。
- `extras.fgeMotion` が無ければ空。壊れていれば読み込みを `Err`（黙って滑るより、道具で作り直せる方がよい）。
- **互換**: `Model3d` は record の別名なので、ゲームが `Model3d` を 1 から組み立てている所は型検査で落ちる。実装の前に `refactor usages` で数え、外のゲームにもあれば、欄を足さず `Gltf` に別の口を作る。

## C. `fge motion`（Go・`go/internal/motion`）

```
fge motion joints <bvh|glb>                 # ジョイントの名前と親子（対応表を書く時に見る）
fge motion build  <名前.motionsrc.json>      # 写して glb を書く
fge motion check  <名前.motionsrc.json>      # 書いた glb を読み直して数で調べる
```

- 入力は BVH だけで始める。FBX は読まない（仕様が公開されていない）。
- 設定は 2 枚。体 1 つに 1 枚（`*.rig.json`）、データ 1 種類に 1 枚（`*.motionsrc.json`）。

```jsonc
// hunter.rig.json — 体の側
{ "glb": "hunter.glb",
  "joints": { "hips": "pelvis", "head": "head", "leftUpperLeg": "legL", "leftLowerLeg": "shinL", "leftFoot": "footL", … },
  "twist": [{ "joint": "foreLowL", "from": "leftHand", "share": 0.6 }, { "joint": "legTopL", "from": "leftUpperLeg", "share": 0.25 }, …],
  "feet": [{ "foot": "leftFoot", "toe": "leftToes", "sole": 0.02 }, …] }

// walk.motionsrc.json — データの側
{ "rig": "hunter.rig.json", "out": "../assets/walk.glb",
  "source": { "unit": 0.01, "up": "Y", "forward": "Z", "joints": { "hips": "Hips", "chest": "Chest4", … } },
  "credit": "The 100STYLE Dataset - Ian Mason", "license": "CC-BY-4.0",
  "clips": [{ "name": "Old_Walk", "file": "Old_FW.bvh", "kind": "loop", "range": [120, 900] },
            { "name": "Roll", "file": "144_01.bvh", "kind": "once", "range": [40, 95] }] }
```

- 左の語は VRM Humanoid の名前。独自の名前を作らない。ひねり用の補助の骨は `twist` に書く（`from` の骨の、長さ方向の回りだけを `share` の割合で受け持つ）。どこにも書かれていない骨（武器の握りなど）はレストのまま。
- 骨は足さない・並べ替えない。クリップはジョイントを番号で引くので、体の glb と番号がずれると別の骨が動く。
- **`credit` と `license` は必須。** glb の `asset.copyright` に入る。`license` に NC（非商用）か ND（改変不可）が入っていれば止め、`"allowRestricted": true` を書いた時だけ通す。データはエンジンにもテンプレートにも入れない。

写す順（gait-gallery で確かめた物）: 向きと道のりを分けて `root` へ → 輪にする → 曲がった区間の傾きと横ずれを記録全体の平均へ戻す → 骨の向きを写す（体格は腰の高さで合わせる）→ 着いた足を床の 1 点に止めて脚を解く（伸びた脚の膝は腿の前の向きから）→ 曲がれない向き・飛ぶ向きを前後からつなぐ → 着いた時刻を `sync` へ。

### `check` の数

**書き出した glb を読み直し、骨を根から組み立てた位置で測る。** 写している途中の目標点で測ると、必ず 0 に近くなる（gait-gallery の「滑り 0.000」がこれだった。読み直して測ると、369 本の足のうち 105 本で 90% 点が 0.05 m/秒を超える。一番低い所から 4 mm 以内を接地とした粗い測り）。

| 数 | 測り方 | 線 |
|---|---|---|
| 足の滑り | 着いている間の足先の速さ − `root` の移動。90% 点 | gait-gallery を測り直してから決める |
| 輪のつなぎ目 | 終わりの前後での、関節の回る速さの飛び | 同上 |
| 1 コマの回り | 30 fps で一番大きい関節 | 90 度で不合格（実測: 歩き方 45・回避 62） |
| 床への入り込み | 足裏の一番低い所 | 0.02 m で不合格 |

線は `bin/lint-rules/motion.json` に置く。まだ測っていない線は数を決めず、C の最初の仕事にする。「着いている間」の決め方（離れた時刻も書くか、高さの幅で見るか）も、そこで決める。

## 入れない物

- 状態の切り替えの表やエディタ・上半身だけの混合・足の坂への接地・3 軸の回りを持つ移動。
- 動きのデータ、名前つきの人物、並べて見る場面。
- 既存プラグインの書き換え。古い版のエンジンへも入るため（`plans/spring-quat-ik.md` と同じ理由）。

## 段（別々の PR）

| 段 | 中身 | 済みと言える条件 |
|---|---|---|
| A | `SyncTrack`・`RootMotion` | 下のテスト。gait-gallery の写しで `Walker` を置き換え、下の測り方で滑りが 0.045 m/秒以下、かつ今の `Walker` の 0.8 倍以下（試算 0.040・0.70 倍） |
| B | glb の `extras.fgeMotion` を読む | extras の無い glb の読み込みが今と同じ。デスクトップとブラウザで同じ値 |
| C | `fge motion` | 100STYLE 300 本と CMU 13 本が門を通る。骨の名前も体格も違う 2 つ目の体でも通る |

A の滑りの測り方: 左右交互の 93 組を、重み 0.5・60 fps・2.5 秒で混ぜる。足先がその足の一番低い所から 10 mm 以内のコマを接地とし、足ごとの速さの中央値を取って、その中央値を見る。
接地の幅で値が変わる（今 → 案: 4 mm で 0.061 → 0.050、10 mm で 0.057 → 0.040、20 mm で 0.051 → 0.037）ので、幅を変えて比べない。

A だけでも、手で書いた時刻と道のりで使える。**C は 2 つ目の体を決めるまで始めない**（1 体だけでは汎用と言えない）。

## テスト（What）

- SyncTrack: 1 本なら進んだ時刻が dt と同じ（印の間がまちまちな物で）・dt を分けても同じ・混ぜても整数の位相で全部が `first` に居る・右の印から始まるクリップ・サイクルの数が違う組・長い dt で何ループもまたぐ `timeSpanAt`・`make` と `group` が断る物・端（重み 0・重みの数違い・NaN）。
- 丸め: float32 にした長さと倍精度の最後のキーで `make` が通る・0.001 秒を超えれば断る。
- RootMotion: 区間を分けて重ねても同じ（曲がる道で）・何ループまたいでも同じ・途中で向きを変えても前へ進む・`worldOffset` の右と前の符号・静止したキー 1 個・断る物。
- 混合: 長さと周期の違う 2 本を半々で混ぜた速さが `Σ w·L / Σ w·T`。
- 読み込み: 左右の反転・extras なし・壊れた extras・Codec の往復。
- motion: 骨 5 本の合成 BVH で、輪・着地・横ずれ・写しの値・制限つきライセンスの停止。実データは入れない。

## 人が決める事

1. A の実装へ進むか（B・C は A の後で改めて聞く）。
2. C の 2 つ目の体をどれにするか。

## 段 A の結果

実装した。滑りは 5.7 → 4.0 cm/秒（0.70 倍・gait-gallery の写しで、engine と同じソースを使って測った）。100 種のうち 94 種が組になる。

## レビューの記録

1 回目 56 点。主な直し: 印に名前を付け `first` で始まりを指す・組を `group` で作り、そろわない物を読み込みで断る・ジョイントから移動を抜く口をやめて glb の `extras` へ・高さは姿勢に残す・duration を必須に・折り返さない `timeSpanAt`・`check` は書き出した glb を測る。

2 回目 84 点（A は下の 3 つを足せば実装してよい・B と C は始める前にもう一度見る）。足した物: float32 の丸めの許し・`first` は 1 サイクルに 1 つ・滑りの測り方の定義。

段 A のコード: 大きすぎる位相と、和が無限大になる重みで `advance` の再帰が終わらない所を直した。
