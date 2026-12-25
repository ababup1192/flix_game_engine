// Skin3d — 3D の場面（Scene3d）の部品。座標の約束は scene3d/Scene3d.flix の頭。

/// ジョイントの木（閉じた型 — make が確かめた物だけ）。並びは親が子より先。
pub mod Skin3d {

    /// ジョイント 1 本の局所の姿勢（親のジョイントの座標で。根は rootTransform の座標で）。
    pub type alias JointPose = { translation = Vec3.Vec3, rotation = Quat.Quat, scale = Vec3.Vec3 }

    type alias SkinRec = { names = Vector[String], parents = Vector[Int32], rest = Vector[JointPose],
                           inverseBinds = Vector[Mat4.Mat4], rootTransform = Mat4.Mat4, indexByName = Map[String, Int32] }

    enum SkinData { case SkinData(SkinRec) }

    pub type alias Skin3d = SkinData

    def recOf(s: Skin3d): SkinRec = let SkinData.SkinData(r) = s; r

    /// 1 体のジョイントの上限。GL の joint texture の 1 行（64 × mat4）と CPU が同じ値を使う。
    pub def maxJoints(): Int32 = 64

    /// names・parents（-1 が根。親の番号は自分より小さい）・レストポーズ・逆バインド行列から作る。
    /// inverseBinds が None ならレストポーズから計算する（レストポーズの joint 行列が単位行列になる物）。
    /// rootTransform = 根のジョイントより上の、ジョイントでないノードの world 行列。
    /// 数の食い違い・上限を超えた数・自分より後ろの親・逆行列の無いレストポーズは Err。回転は長さ 1 に直す。
    pub def make(spec: { names = Vector[String], parents = Vector[Int32], rest = Vector[JointPose],
                         inverseBinds = Option[Vector[Mat4.Mat4]], rootTransform = Mat4.Mat4 }): Result[String, Skin3d] =
        let count = Vector.length(spec#names);
        let rest = Vector.map(p -> { rotation = Quat.normalized(p#rotation) | p }, spec#rest);
        let badParent = Vector.range(0, count)
            |> Vector.exists(i -> { let p = Vector.get(i, spec#parents); p < -1 or p >= i });
        if (count == 0) Err("Skin3d: ジョイントが 1 本も無い")
        else if (count > maxJoints()) Err("Skin3d: ジョイントが ${count} 本（上限 ${maxJoints()} 本）")
        else if (Vector.length(spec#parents) != count or Vector.length(rest) != count)
            Err("Skin3d: names・parents・rest の数が食い違う")
        else if (badParent) Err("Skin3d: 親の番号が -1 か自分より小さい数でない（親が子より先の並びにする）")
        else {
            let bindsR = match spec#inverseBinds {
                case Some(binds) =>
                    if (Vector.length(binds) != count) Err("Skin3d: inverseBinds の数が ${Vector.length(binds)}（ジョイントは ${count} 本）")
                    else Ok(binds)
                case None => restInverseBinds(spec#rootTransform, spec#parents, rest)
            };
            Result.map(binds -> SkinData.SkinData({
                names = spec#names, parents = spec#parents, rest = rest, inverseBinds = binds,
                rootTransform = spec#rootTransform,
                indexByName = Vector.range(0, count) |> Vector.foldRight((i, m) -> Map.insert(Vector.get(i, spec#names), i, m), Map.empty())
            }), bindsR)
        }

    def restInverseBinds(root: Mat4.Mat4, parents: Vector[Int32], rest: Vector[JointPose]): Result[String, Vector[Mat4.Mat4]] =
        let worlds = jointWorlds(parents, rest);
        Vector.range(0, Vector.length(rest))
            |> Vector.toList
            |> List.map(i -> Mat4.inverse(Mat4.mul(root, Vector.get(i, worlds)))
                             |> Option.toOk("Skin3d: ジョイント ${i} のレストポーズの行列に逆行列が無い（倍率 0 など）"))
            |> List.sequence
            |> Result.map(List.toVector)

    /// ジョイントごとの「根からの行列」（rootTransform は掛けない）。parents は親が子より先の並び。
    /// local の数が parents より少なければ、足りない所は単位の姿勢として重ねる。
    /// 親が自分より後ろ（並びの約束が破れた物）は、親を単位の行列として重ねる。
    pub def jointWorlds(parents: Vector[Int32], local: Vector[JointPose]): Vector[Mat4.Mat4] = region rc {
        let worlds = Array.repeat(rc, Vector.length(parents), Mat4.identity());
        Vector.forEachWithIndex((i, parent) -> {
            let localMat = Vector.nth(i, local) |> Option.map(jointPoseToMat4) |> Option.getWithDefault(Mat4.identity());
            let world = if (parent < 0) localMat
                        else Mat4.mul(if (parent < i) Array.get(parent, worlds) else Mat4.identity(), localMat);
            Array.put(world, i, worlds)
        }, parents);
        Array.toVector(worlds)
    }

    /// ジョイントごとの「根からの向き」（回転だけを親から順に重ねた物。rootTransform と倍率は入らない）。
    /// jointWorlds の行列の向きと同じになるのは、祖先の倍率が縦横同じで正の時だけ。数と並びの食い違いは jointWorlds と同じに扱う。
    pub def jointWorldRotations(parents: Vector[Int32], local: Vector[JointPose]): Vector[Quat.Quat] =
        Vector.unzip(rotated(parents, _ -> None, local)) |> fst

    /// rotationOf が向きを返すジョイントの「根からの向き」がその値になるように、局所の姿勢 local の回転を直す。
    /// rotationOf はジョイントの番号を受け取る。None のジョイントは局所の回転のまま親に付いて回る。平行移動と倍率は変えない。local の回転は長さ 1 として読む。
    /// 返す数は parents と同じで、local が足りない分は単位の姿勢になる（レストポーズで埋めたい時は、渡す前に埋める）。
    /// アニメーションの上に IK をかける例（脚。足首の向きは元のまま）:
    ///   let world = Skin3d.jointWorlds(parents, local); let turns = Skin3d.jointWorldRotations(parents, local);
    ///   let at = i -> Mat4.apply(Vector.get(i, world), Vec3.zero());
    ///   let r = Ik3d.solveTwoBone({ root = at(thigh), target = foot, upper = Vec3.length(Vec3.sub(at(shin), at(thigh))),
    ///                               lower = Vec3.length(Vec3.sub(at(ankle), at(shin))), bend = forward, maxExtension = 0.998 });
    ///   let q1 = Quat.mul(Quat.rotationArc(Vec3.sub(at(shin), at(thigh)), Vec3.sub(r#mid, at(thigh))), Vector.get(thigh, turns));
    ///   let q2 = Quat.mul(Quat.rotationArc(Vec3.sub(at(ankle), at(shin)), Vec3.sub(r#tip, r#mid)), Vector.get(shin, turns));
    ///   let rotationOf = i -> if (i == thigh) Some(q1) else if (i == shin) Some(q2)
    ///                         else if (i == ankle) Some(Vector.get(ankle, turns)) else None;
    ///   Skin3d.withWorldRotations(parents, rotationOf, local)
    // WhyNot: 向きを Map で受けない — 毎コマ・1 体ごとに呼ぶので、そのたびに木を組むことになる。
    pub def withWorldRotations(parents: Vector[Int32], rotationOf: Int32 -> Option[Quat.Quat], local: Vector[JointPose]): Vector[JointPose] =
        Vector.unzip(rotated(parents, rotationOf, local)) |> snd

    // ジョイントごとの（根からの向き, 局所の姿勢）。
    def rotated(parents: Vector[Int32], rotationOf: Int32 -> Option[Quat.Quat], local: Vector[JointPose]): Vector[(Quat.Quat, JointPose)] = region rc {
        let still = { translation = Vec3.zero(), rotation = Quat.identity(), scale = Vec3.one() };
        let done = Array.repeat(rc, Vector.length(parents), (Quat.identity(), still));
        Vector.forEachWithIndex((i, parent) -> {
            let pose = Vector.nth(i, local) |> Option.getWithDefault(still);
            let above = if (parent >= 0 and parent < i) fst(Array.get(parent, done)) else Quat.identity();
            let row = match rotationOf(i) {
                case None    => (Quat.mul(above, pose#rotation), pose)
                case Some(q) =>
                    let turned = Quat.normalized(q);
                    (turned, { rotation = Quat.mul(Quat.inverse(above), turned) | pose })
            };
            Array.put(row, i, done)
        }, parents);
        Array.toVector(done)
    }

    /// 局所の姿勢の行列（平行移動 × 回転 × 倍率）。
    pub def jointPoseToMat4(p: JointPose): Mat4.Mat4 =
        Mat4.mul(Mat4.translate(p#translation), Mat4.mul(Quat.toMat4(p#rotation), Mat4.scale(p#scale)))

    pub def jointCount(s: Skin3d): Int32 = Vector.length(recOf(s)#names)

    /// 名前からジョイントの番号（同じ名前が 2 つあれば前の物）。
    pub def jointIndex(s: Skin3d, name: String): Option[Int32] = Map.get(name, recOf(s)#indexByName)

    /// ジョイントの名前（番号の順）。
    pub def names(s: Skin3d): Vector[String] = recOf(s)#names

    /// 親の番号（根は -1）。
    pub def parents(s: Skin3d): Vector[Int32] = recOf(s)#parents

    pub def restPose(s: Skin3d): Vector[JointPose] = recOf(s)#rest

    /// 逆バインド行列（番号の順）。
    pub def inverseBinds(s: Skin3d): Vector[Mat4.Mat4] = recOf(s)#inverseBinds

    pub def rootTransform(s: Skin3d): Mat4.Mat4 = recOf(s)#rootTransform
}
