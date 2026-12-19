mod Render3d.GlLight {
    import fge.gl.GlContext
    use Render3d.{LightData}
    use Render3d.Uniforms.{R3dUniform, UniformLocations, has, putChanged1f, putChanged1fv, putChanged1i, putChanged2fv, putChanged3fv, putChanged4f}

    /// 空の太陽の 3 つの uniform を渡す（宣言していないプログラムは何も呼ばない。空と +sr の材質のプログラムが宣言する）。
    pub def putSkySun(gl: GlContext, locs: UniformLocations, direction: Array[Float32, Global], disk: Array[Float32, Global], glow: Array[Float32, Global]): Unit \ IO =
        if (not has(R3dUniform.SkySunDir, locs)) ()
        else {
            putChanged4f(gl, locs, R3dUniform.SkySunDir, direction);
            putChanged4f(gl, locs, R3dUniform.SkySunDisk, disk);
            putChanged4f(gl, locs, R3dUniform.SkySunGlow, glow)
        }

    /// 場面の光をプログラムへ差す。前に差した値と同じ物は GL を呼ばない（ここで差す handle は putLights 以外から差さない）。
    pub def putLights(gl: GlContext, locs: UniformLocations, d: LightData): Unit \ IO =
        putChanged3fv(gl, locs, R3dUniform.Ambient, d#ambient);
        putChanged1f(gl, locs, R3dUniform.Hemisphere, d#hemisphere);
        putChanged1i(gl, locs, R3dUniform.ToonSteps, d#toonSteps);
        let Render3d.LocalLightValues.LocalLightValues(pointCount, pointPos, pointColor, pointRange, spotCount, spotPos, spotDir, spotColor, spotRange, spotCone) = d#localLights;
        putChanged1i(gl, locs, R3dUniform.PointCount, pointCount);
        putChanged3fv(gl, locs, R3dUniform.PointPos, pointPos);
        putChanged3fv(gl, locs, R3dUniform.PointColor, pointColor);
        putChanged1fv(gl, locs, R3dUniform.PointRange, pointRange);
        putChanged1i(gl, locs, R3dUniform.SpotCount, spotCount);
        putChanged3fv(gl, locs, R3dUniform.SpotPos, spotPos);
        putChanged3fv(gl, locs, R3dUniform.SpotDir, spotDir);
        putChanged3fv(gl, locs, R3dUniform.SpotColor, spotColor);
        putChanged1fv(gl, locs, R3dUniform.SpotRange, spotRange);
        putChanged2fv(gl, locs, R3dUniform.SpotCone, spotCone);
        putChanged1i(gl, locs, R3dUniform.FogOn, d#fogOn);
        putChanged3fv(gl, locs, R3dUniform.FogColor, d#fogColor);
        putChanged2fv(gl, locs, R3dUniform.FogRange, d#fogRange);
        putChanged3fv(gl, locs, R3dUniform.Eye, d#eye);
        putChanged3fv(gl, locs, R3dUniform.SunDir, d#sunDir);
        putChanged3fv(gl, locs, R3dUniform.SunColor, d#sunColor);
        putChanged1f(gl, locs, R3dUniform.InverseUnitsPerMeterSquared, d#inverseUnitsPerMeterSquared);
        putChanged4f(gl, locs, R3dUniform.Psx, d#psx);
        putChanged4f(gl, locs, R3dUniform.PsxTarget, d#psxTarget);
        putChanged1f(gl, locs, R3dUniform.VertexSnap, d#vertexSnap);
        putChanged3fv(gl, locs, R3dUniform.Sh, d#sh);
        putChanged1f(gl, locs, R3dUniform.SkyContribution, d#skyContribution);
        putChanged4f(gl, locs, R3dUniform.AoValues, d#aoValues);
        // 写しの絵の矩形は場面の描き先の矩形（psxTarget）と同じ値。
        putChanged4f(gl, locs, R3dUniform.OpaqueCopyFrame, d#psxTarget);
        putChanged1i(gl, locs, R3dUniform.AoMask, Render3d.GlScreenPasses.maskTextureUnit());
        putReflection(gl, locs, d)

    /// 映り込みに使う空の 3 色と curve を渡す（metallic と roughness を持つ材質のプログラムだけが宣言している。無いプログラムは何も呼ばない）。
    // WhyNot: uZenith を宣言しないプログラムで残りの 11 個の handle を 1 つずつ引かない — 持たないプログラムが大半で、毎回 11 回の無駄な表引きになる。
    def putReflection(gl: GlContext, locs: UniformLocations, d: LightData): Unit \ IO =
        if (not has(R3dUniform.Zenith, locs)) ()
        else {
            let Render3d.ReflectionValues.ReflectionValues(reflectZenith, reflectHorizon, reflectGround, reflectCurve, skySunDir, skySunDisk, skySunGlow, envOn, envBoxOn, envBoxMin, envBoxMax, envBoxCenter, envLevels, envIntensity, envSrgb) = d#reflections;
            putSkySun(gl, locs, skySunDir, skySunDisk, skySunGlow);
            putChanged3fv(gl, locs, R3dUniform.Zenith, reflectZenith);
            putChanged3fv(gl, locs, R3dUniform.Horizon, reflectHorizon);
            putChanged3fv(gl, locs, R3dUniform.Ground, reflectGround);
            putChanged1f(gl, locs, R3dUniform.Curve, reflectCurve);
            putChanged1i(gl, locs, R3dUniform.EnvOn, envOn);
            if (envOn == 0) ()
            else {
                putChanged1i(gl, locs, R3dUniform.EnvBoxOn, envBoxOn);
                putChanged3fv(gl, locs, R3dUniform.EnvBoxMin, envBoxMin);
                putChanged3fv(gl, locs, R3dUniform.EnvBoxMax, envBoxMax);
                putChanged3fv(gl, locs, R3dUniform.EnvBoxCenter, envBoxCenter);
                putChanged1f(gl, locs, R3dUniform.EnvLevels, envLevels);
                putChanged1f(gl, locs, R3dUniform.EnvIntensity, envIntensity);
                putChanged1i(gl, locs, R3dUniform.EnvSrgb, envSrgb)
            }
        }
}
