package complexity;

import java.util.TreeMap;
import java.util.StringJoiner;

/** Opt-in JVM diagnostic. Collect separately from timing runs. */
public final class LoopCounts {
    private static final TreeMap<String, long[]> totals = new TreeMap<>();
    private LoopCounts() {}

    /** Record one completed invocation, including early exits. */
    public static synchronized void record(String def, long input, long iterations) {
        if (input < 0 || iterations < 0 || def.isEmpty() ||
                !def.codePoints().allMatch(c -> Character.isLetterOrDigit(c) || "_.$'".indexOf(c) >= 0))
            throw new IllegalArgumentException(def);
        long[] c = totals.computeIfAbsent(def, k -> new long[3]);
        c[0] = Math.incrementExact(c[0]);
        c[1] = Math.addExact(c[1], input);
        c[2] = Math.addExact(c[2], iterations);
    }

    public static synchronized String drain() {
        StringJoiner out = new StringJoiner(",", "{", "}");
        totals.forEach((name,c) -> out.add("\"" + name + "\":{\"Calls\":" + c[0]
            + ",\"Input\":" + c[1] + ",\"Iterations\":" + c[2] + "}"));
        totals.clear();
        return out.toString();
    }
}
