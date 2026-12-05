// Physics.Internal.Keys — 組の鍵・id の二分探索・有限の判定。PhysicsWorld2d と PhysicsWorld3d が同じ式を使い、warm start の鍵が 2 か所で分かれない。
// 決まり: HashMap を使わない（並んだ Vector の二分探索）。ゲームからは呼ばない。
pub mod Physics.Internal.Keys {

    /// 組 (a, b)（a < b の id）の鍵。a を上の 32 bit・b を下の 32 bit に置くので、id の値の範囲によらずぶつからない。
    pub def pairKey(a: Int32, b: Int32): Int64 =
        Int64.bitwiseOr(Int64.leftShift(Int32.toInt64(a), 32), Int64.bitwiseAnd(Int32.toInt64(b), 4294967295i64))

    pub def pairA(key: Int64): Int32 = Int64.tryToInt32(Int64.rightShift(key, 32)) |> Option.getWithDefault(0)

    pub def pairB(key: Int64): Int32 =
        let low = Int64.bitwiseAnd(key, 4294967295i64);
        Int64.tryToInt32(if (low > 2147483647i64) low - 4294967296i64 else low) |> Option.getWithDefault(0)

    /// 並んだ keys の lo〜hi から key の位置（無ければ -1）。
    pub def searchKey(key: Int64, keys: Vector[Int64], lo: Int32, hi: Int32): Int32 =
        if (lo > hi) -1
        else {
            let mid = lo + (hi - lo) / 2;
            let k = Vector.get(mid, keys);
            if (k == key) mid else if (k < key) searchKey(key, keys, mid + 1, hi) else searchKey(key, keys, lo, mid - 1)
        }

    /// 並んだ ids から id の位置（無ければ None）。
    pub def indexOf(id: Int32, ids: Vector[Int32]): Option[Int32] = searchId(id, ids, 0, Vector.length(ids) - 1)

    def searchId(id: Int32, ids: Vector[Int32], lo: Int32, hi: Int32): Option[Int32] =
        if (lo > hi) None
        else {
            let mid = lo + (hi - lo) / 2;
            let k = Vector.get(mid, ids);
            if (k == id) Some(mid) else if (k < id) searchId(id, ids, mid + 1, hi) else searchId(id, ids, lo, mid - 1)
        }

    /// id を入れる位置（id より小さい物の数）。
    pub def insertionPoint(id: Int32, ids: Vector[Int32]): Int32 = lowerBound(id, ids, 0, Vector.length(ids))

    def lowerBound(id: Int32, ids: Vector[Int32], lo: Int32, hi: Int32): Int32 =
        if (lo >= hi) lo
        else {
            let mid = lo + (hi - lo) / 2;
            if (Vector.get(mid, ids) < id) lowerBound(id, ids, mid + 1, hi) else lowerBound(id, ids, lo, mid)
        }

    pub def isFinite(x: Float64): Bool = not Float64.isNan(x) and not Float64.isInfinite(x)
}
