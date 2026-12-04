package fge.teavmfix;

/**
 * Thread.startVirtualThread と Thread.ofVirtual().unstarted / start の付け替え先（Rewrite が呼び出しを向ける）。
 * TeaVM の Thread は緑スレッドなので普通の Thread で足りる。
 */
public final class VirtualThreads {
    private VirtualThreads() { }

    public static Thread startVirtualThread(Runnable task) {
        Thread thread = new Thread(task);
        thread.start();
        return thread;
    }

    // WhyNot: Builder の代わりの物を返さない — 受け取る unstarted・start も付け替えるので、中身を見る手が無い。
    public static Object ofVirtual() {
        return null;
    }

    public static Thread unstarted(Object builder, Runnable task) {
        return new Thread(task);
    }

    public static Thread start(Object builder, Runnable task) {
        return startVirtualThread(task);
    }
}
