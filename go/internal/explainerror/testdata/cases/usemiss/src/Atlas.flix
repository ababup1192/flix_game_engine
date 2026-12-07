mod Atlas {
    pub def make(): Texture3d.Texture3d =
        Texture3d.fromArgb(1, 2) |> Texture3d.build
    pub def clamp3(x: Float64): Float64 = Num.clamp(0.0, 1.0, x) + Num.sqrt(x)
    pub def other(x: Float64): Float64 = Num.clamp(0.0, 1.0, x) + beatOf(x) + beatOf(x)
}
