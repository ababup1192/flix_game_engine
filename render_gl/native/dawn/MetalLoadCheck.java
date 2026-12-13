package fge.webgpu.dawn;

import com.github.xpenatan.webgpu.WGPUSurfaceGetCurrentTextureStatus;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import fge.webgpu.SurfaceStatus;

/** GPU を作らず、jar が同居する時の選択と JNI のタイムアウト値を検査する。 */
final class MetalLoadCheck {
    public static void main(String[] args) throws Exception {
        boolean fixed = args[0].equals("fixed");
        String suffix = fixed ? "-dawn-metal1" : "-dawn";
        if (DawnNatives.HAS_METAL_FIX != fixed || !DawnWebGpu.defaultNativeDir().endsWith(suffix))
            throw new AssertionError("unexpected native cache");
        Path dir = Path.of(args[1]);
        DawnNatives.load(dir.toString(), "");
        String file = "libjWebGPUarm64.dylib";
        String path = fixed ? "native/dawn-0.3.4-metal1/" : "native/dawn/";
        try (var resource = MetalLoadCheck.class.getClassLoader().getResourceAsStream(path + file)) {
            if (!Arrays.equals(resource.readAllBytes(), Files.readAllBytes(dir.resolve(file))))
                throw new AssertionError("loaded wrong native");
        }
        if (DawnFormats.surfaceStatus(WGPUSurfaceGetCurrentTextureStatus.Timeout) != SurfaceStatus.TIMEOUT)
            throw new AssertionError("timeout status");
        System.out.println(args[0] + " JNI OK");
    }
}
