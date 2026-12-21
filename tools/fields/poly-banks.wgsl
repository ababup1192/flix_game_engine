// The XZ coordinates are shared across neighbouring rows. Waves use a separate surface.
fn stripCenter(z:f32)->f32 {
    return .106*min(z,15.)*sin(z*.58-1.51)-.11;
}
fn stripWidth(z:f32)->f32 {
    return 1.02+.033*z+.12*sin(2.2*z);
}
fn stripSlope(z:f32)->f32 {
    let phase=z*.58-1.51;
    return .106*(select(0.,sin(phase),z<15.)+.58*min(z,15.)*cos(phase));
}
