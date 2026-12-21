import fge.webgpu.*;
import fge.webgpu.dawn.DawnWebGpu;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Locale;

/** 字幕、画素の転送、エンコードを含めない ComputeGrid2D の GPU 計測。 */
public final class Measure {
    private static final int STYLE = Integer.parseInt(System.getenv().getOrDefault("STYLE","0"));
    private static final int HZ = 120, WARMUP = 16, BATCH = 1;
    private static final int QUERIES = 4, BYTES = QUERIES * Long.BYTES;

    private static double median(long[] sorted) {
        int n = sorted.length;
        return (sorted[(n - 1) / 2] + sorted[n / 2]) / 2_000_000.0;
    }

    private static double p95(long[] sorted) {
        return sorted[(int)Math.ceil(sorted.length * .95) - 1] / 1_000_000.0;
    }

    private static void measure(WebGpu gpu, QuerySet queries, Buffer results, Buffer readback,
                                ComputeGrid2D grid, String key, boolean fast, int frames) {
        long[] step = new long[frames], resolve = new long[frames], total = new long[frames];
        var data = ByteBuffer.allocateDirect(BATCH * BYTES).order(ByteOrder.LITTLE_ENDIAN);
        // 別のフレームと処理が重なると時間を切り分けられないため、毎回クエリの完了を待つ。
        for (int first = -WARMUP; first < frames; first += BATCH) {
            int count = Math.min(BATCH, frames - first);
            var enc = gpu.createCommandEncoder(key);
            for (int i = 0; i < count; i++) {
                int q = QUERIES * i;
                grid.stepTimer().timestampWrites(queries, q, q + 1);
                grid.resolveTimer().timestampWrites(queries, q + 2, q + 3);
                int tick = WARMUP + first + i;
                double t = (double) tick / HZ;
                if (!grid.encode(enc, t, Weather.at(t, fast, STYLE)) || grid.currentTick() != tick)
                    throw new IllegalStateException("grid tick " + tick);
            }
            enc.resolveQuerySet(queries, 0, QUERIES * count, results, 0);
            enc.copyBufferToBuffer(results, 0, readback, 0, BYTES * count);
            gpu.submit(enc.finish());
            grid.afterSubmit();
            gpu.readBuffer(readback, 0, BYTES * count, data.clear());
            if (gpu.errorCount() != 0) throw new IllegalStateException(gpu.lastError());
            if (first < 0) continue;
            for (int i = 0; i < count; i++) {
                int base = i * BYTES, frame = first + i;
                long a = data.getLong(base), b = data.getLong(base + 8);
                long c = data.getLong(base + 16), d = data.getLong(base + 24);
                if (b < a || d < c) throw new IllegalStateException("invalid GPU timestamps");
                step[frame] = b - a;
                resolve[frame] = d - c;
                // パス間の待ち時間と重複区間を含めず、同じフレームごとに合計してから集計する。
                long overlap = Math.max(0, Math.min(b, d) - Math.max(a, c));
                total[frame] = step[frame] + resolve[frame] - overlap;
            }
        }
        Arrays.sort(step);
        Arrays.sort(resolve);
        Arrays.sort(total);
        if (total[frames - 1] == 0)
            throw new IllegalStateException("GPU timestamps are all zero or below timer resolution");
        System.out.printf(Locale.ROOT, "%s,%s,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f%n",
            key, fast ? "fast" : "high", frames, median(step), p95(step), median(resolve),
            p95(resolve), median(total), p95(total));
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 4) throw new IllegalArgumentException("Measure DIR WIDTH FRAMES PRESET...");
        Path root = Path.of(args[0]);
        int w = Integer.parseInt(args[1]), h = w * 9 / 16, n = Integer.parseInt(args[2]);
        if (STYLE < 0 || STYLE > 5) throw new IllegalArgumentException("STYLE must be 0..5");
        if (w <= 0 || w % 16 != 0 || n <= 0) throw new IllegalArgumentException("width or frames");
        WebGpu gpu = DawnWebGpu.open("");
        QuerySet queries = null;
        Buffer results = null, readback = null;
        try {
            System.err.printf("%s | %dx%d | %d Hz | warmup %d | batch %d%n",
                gpu.adapterInfo(), w, h, HZ, WARMUP, BATCH);
            if (!gpu.hasTimestampQuery())
                throw new UnsupportedOperationException("GPU が timestamp-query に対応していません");
            queries = gpu.createTimestampQuerySet("grid", QUERIES * BATCH);
            results = gpu.createBuffer("queries", BYTES * BATCH, BufferUsage.QUERY_RESOLVE | BufferUsage.COPY_SRC);
            readback = gpu.createBuffer("timings", BYTES * BATCH, BufferUsage.COPY_DST | BufferUsage.MAP_READ);
            System.out.println("preset,mode,frames,step_median_ms,step_p95_ms,resolve_median_ms,resolve_p95_ms,total_median_ms,total_p95_ms");
            for (int i = 3; i < args.length; i++) {
                Path dir = root.resolve(args[i]);
                String step = Files.readString(dir.resolve("step.wgsl"));
                String resolve = Files.readString(dir.resolve("resolve.wgsl"));
                for (boolean fast : new boolean[]{false, true}) {
                    try (var grid = new ComputeGrid2D(gpu, w, h, HZ, step, resolve, 1, 1, 1)) {
                        measure(gpu, queries, results, readback, grid, args[i], fast, n);
                    }
                }
            }
        } finally {
            if (readback != null) readback.destroy();
            if (results != null) results.destroy();
            if (queries != null) queries.destroy();
            gpu.destroy();
        }
    }
}
