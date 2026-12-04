package fge.teavmfix;

/** Runtime.availableProcessors の付け替え先。TeaVM は navigator.hardwareConcurrency を返すが、TeaVM の Thread は緑スレッドで並列にならない。 */
public final class Runtimes {
    private Runtimes() { }

    public static int availableProcessors(Runtime runtime) {
        return 1;
    }
}
