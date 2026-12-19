// HashCollisionTest — 中身のハッシュ（MaterialFields#shaderHash・Mesh3d.contentHash・Texture3d.contentHash）がぶつかった時に、引き当てた後の確かめの道が働くかを
// engine のリポの門（テスト・gl-parity）で試す口。環境変数 FGE_HASH_COLLIDE=1 の時だけハッシュを下位 4 bit に絞り、
// 中身の違う物が同じ鍵になる場面をわざと作る。ブラウザ版（TeaVM）では System.getenv が null なので常に切り。
// 描き出しのキャッシュの鍵（DrawHash の SHA-256）と絵の名前（Texture3d.name）は絞らない（確かめの道が無い）。
pub mod HashCollisionTest {
    import java.util.Objects
    import java.lang.System

    /// FGE_HASH_COLLIDE=1 なら h の下位 4 bit、それ以外は h のまま。
    // WhyNot: ProcessEnv の snapshot を引数で受けない — 鍵を求めるのは engine の純粋な値の lazy の中で、入口から渡す道が無い。
    // WhyNot: 読んだ値をプロセスで 1 回に控えない — engine は Java の static を持てない。読むのは鍵を初めて求めた時（lazy の中）だけ。
    pub def maskHash(h: Int64): Int64 =
        if (isOn()) Int64.bitwiseAnd(h, 15i64) else h

    def isOn(): Bool =
        unsafe IO {
            let v = System.getenv("FGE_HASH_COLLIDE");
            not Objects.isNull(v) and v == "1"
        }
}
