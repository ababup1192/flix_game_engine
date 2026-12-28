// flix test のテストを 1 件ずつ流す TestRunner を、いくつかのスレッドで流す TestRunner に差し替える（bin/flix が FGE_TEST_JOBS の時だけ ParallelTestMain から起こす）。
// 一覧・名前・Skip・表示・合否の数え方は flix.jar の Tester のまま。結果は 1 件ずつの時と同じ並びで渡す。
// WhyNot: テストの入口を並べた .flix を生成しない — 名前の拾い方・pub でないテスト・コンパイルエラーの場所が、本物の flix test とずれる。
package ca.uwaterloo.flix.tools;

import ca.uwaterloo.flix.api.Flix;
import ca.uwaterloo.flix.util.Duration;
import java.io.ByteArrayOutputStream;
import java.io.OutputStream;
import java.io.PrintStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import scala.jdk.javaapi.CollectionConverters;

public class Tester$TestRunner extends Thread {
    /** 1 本のスレッドに見込むヒープ。上限が小さい機械では、この分だけ同時に流す数を減らす。 */
    private static final long HEAP_PER_JOB = 1536L << 20;

    private final ConcurrentLinkedQueue<Tester.TestEvent> queue;
    private final List<Tester.TestCase> tests;
    /** 今流れているテスト。持ち主の決まらない標準エラーは、この全部に数える（余分な赤は流し直しで消える）。 */
    private final Set<Run> running = ConcurrentHashMap.newKeySet();
    /** この出力を書いたスレッドのテスト。テストが起こした子のスレッドにも引き継ぐ。 */
    private final InheritableThreadLocal<Run> owner = new InheritableThreadLocal<>();

    public Tester$TestRunner(ConcurrentLinkedQueue<Tester.TestEvent> queue, scala.collection.immutable.Vector<Tester.TestCase> tests, Flix flix) {
        this.queue = queue;
        this.tests = CollectionConverters.asJava(tests);
    }

    /** テスト 1 件を 1 回流した結果。 */
    private static final class Run {
        final Tester.TestCase test;
        final ByteArrayOutputStream out = new ByteArrayOutputStream();
        final ByteArrayOutputStream err = new ByteArrayOutputStream();
        final Thread thread = Thread.currentThread();
        Throwable thrown;
        long nanos;
        // WhyNot: 読むたびに err から決めない — 子のスレッドが遅れて書くと、流し直すかどうかと表示の合否が食い違う。
        boolean passed;

        Run(Tester.TestCase test) { this.test = test; }

        String reason() {
            if (thrown == null) return "標準エラーへ書いた: " + err.toString().lines().findFirst().orElse("");
            return thrown.toString().lines().findFirst().orElse("");
        }

        /** Tester と同じ並び: 標準出力・標準エラー・（あれば）スタック。 */
        Tester.TestEvent event() {
            Duration took = new Duration(nanos);
            if (passed) return new Tester$TestEvent$Success(test.sym(), took);
            List<String> lines = new ArrayList<>();
            if (thrown == null) lines.add("Std Err Output");
            out.toString().lines().forEach(lines::add);
            err.toString().lines().forEach(lines::add);
            if (thrown != null) {
                StringWriter trace = new StringWriter();
                thrown.printStackTrace(new PrintWriter(trace, true));
                trace.toString().lines().forEach(lines::add);
            }
            return new Tester$TestEvent$Failure(test.sym(), CollectionConverters.asScala(lines).toList(), took);
        }
    }

    @Override
    public void run() {
        long began = System.nanoTime();
        int jobs = jobs();
        PrintStream realOut = System.out;
        PrintStream realErr = System.err;
        PrintStream routedOut = new PrintStream(new Router(realOut, false), true);
        PrintStream routedErr = new PrintStream(new Router(realErr, true), true);
        System.setOut(routedOut);
        System.setErr(routedErr);
        List<String> notes = new ArrayList<>();
        List<String> onlyAlone = new ArrayList<>();
        ExecutorService pool = Executors.newFixedThreadPool(jobs);
        try {
            // WhyNot: 時間切れを置かない — 長いテストと、互いを待って止まったテストを見分けられない。
            List<Future<Run>> first = new ArrayList<>();
            for (Tester.TestCase test : tests) first.add(test.skip() ? null : pool.submit(() -> runOnce(test)));
            for (int i = 0; i < tests.size(); i++) {
                Tester.TestCase test = tests.get(i);
                if (test.skip()) {
                    queue.add(new Tester$TestEvent$Skip(test.sym()));
                    continue;
                }
                queue.add(new Tester$TestEvent$Before(test.sym()));
                Run result = first.get(i).get();
                if (!result.passed) {
                    // WhyNot: 赤をすぐ信じない — 同じファイルや大域の値の取り合いは、並べたせいで別のテストまで落とす。
                    for (Future<Run> other : first) if (other != null) other.get();
                    System.setOut(routedOut);
                    System.setErr(routedErr);
                    String reason = result.reason();
                    result = runOnce(test);
                    if (result.passed) onlyAlone.add(test.sym() + "（" + reason + "）");
                    // WhyNot: 別の JVM で流し直さない — もう一度コンパイルする時間がかかる。初期化の途中で落ちたクラスは同じ JVM では戻らないので、知らせだけ出す。
                    else if (result.thrown instanceof NoClassDefFoundError)
                        notes.add("同時に流した時にクラスの初期化が落ちた後の赤かもしれない。FGE_TEST_JOBS=1 で確かめる: " + test.sym());
                }
                waitForReporter();
                realOut.write(result.out.toByteArray());
                realOut.flush();
                queue.add(result.event());
            }
            if (!onlyAlone.isEmpty())
                notes.add("同時に流すと落ち、1 件だけの流し直しで通った " + onlyAlone.size() + " 件: "
                    + String.join("・", onlyAlone.subList(0, Math.min(3, onlyAlone.size()))) + (onlyAlone.size() > 3 ? "・ほか" : ""));
            if (System.out != routedOut || System.err != routedErr)
                notes.add("System.setOut・setErr で出力を替えたまま終わったテストがある。FGE_TEST_JOBS=1 で確かめる");
            // WhyNot: ここで書かない — 結果の表示は別のスレッドで、行の途中に割り込む。
            if (!notes.isEmpty()) Runtime.getRuntime().addShutdownHook(new Thread(() -> {
                for (String note : notes) realOut.println("[flix-test] " + note);
                realOut.flush();
            }));
        } catch (Throwable e) {
            // WhyNot: 投げたままにしない — Finished が来ないと TestReporter が待ち続け、flix test が終わらない。
            try {
                e.printStackTrace(realErr);
                realErr.println("[flix-test] 同時に流せなかった。FGE_TEST_JOBS=1 で流し直す");
            } finally {
                Runtime.getRuntime().halt(1);
            }
        } finally {
            pool.shutdown();
            System.setOut(realOut);
            System.setErr(realErr);
        }
        queue.add(new Tester$TestEvent$Finished(new Duration(System.nanoTime() - began)));
    }

    /** 渡した結果を TestReporter が読むまで待つ。 */
    private void waitForReporter() throws InterruptedException {
        // WhyNot: 読むまで待ち続けない — TestReporter が例外で止まっていると終わらない。
        for (int i = 0; i < 1000 && !queue.isEmpty(); i++) Thread.sleep(1);
    }

    private static int jobs() {
        long byHeap = Runtime.getRuntime().maxMemory() / HEAP_PER_JOB;
        return (int) Math.max(1, Math.min(byHeap, Integer.getInteger("fge.test.jobs", 1)));
    }

    private Run runOnce(Tester.TestCase test) {
        Run run = new Run(test);
        owner.set(run);
        running.add(run);
        long began = System.nanoTime();
        try {
            test.run().apply();
        } catch (Throwable e) {
            run.thrown = e;
        } finally {
            run.nanos = System.nanoTime() - began;
            running.remove(run);
            owner.remove();
            run.passed = run.thrown == null && run.err.size() == 0;
        }
        return run;
    }

    /** 書いたスレッドのテストへ出力を分ける。 */
    private final class Router extends OutputStream {
        private final PrintStream real;
        private final boolean isErr;

        Router(PrintStream real, boolean isErr) { this.real = real; this.isErr = isErr; }

        @Override
        public void write(int b) { write(new byte[] {(byte) b}, 0, 1); }

        @Override
        public void write(byte[] bytes, int from, int length) {
            Run mine = owner.get();
            // WhyNot: 子のスレッドの標準エラーは、引き継いだ持ち主だけに数えない — 使い回しのスレッドでは、作ったテストと今書かせたテストが違う。
            if (mine != null && running.contains(mine) && (!isErr || Thread.currentThread() == mine.thread)) {
                append(mine, bytes, from, length);
                return;
            }
            if (isErr) for (Run run : running) append(run, bytes, from, length);
            real.write(bytes, from, length);
        }

        private void append(Run run, byte[] bytes, int from, int length) {
            (isErr ? run.err : run.out).write(bytes, from, length);
        }
    }
}
