package fge.web;

import org.teavm.jso.JSBody;

/** 頁と canvas の API（時刻・知らせ・canvas の画素の大きさ・全画面・起動の進み具合・終わりの画面・入力のコマの切り替え）。中身は fge-web.js。 */
public final class Browser {
    private Browser() { }

    /** 頁を開いてからの時刻（ms・小数）。 */
    @JSBody(script = "return performance.now();")
    public static native double now();

    /** 頁の URL のクエリの鍵と値（デコード済み・並び順）を [鍵1, 値1, 鍵2, 値2, …] に並べた物。 */
    @JSBody(script = "return fgeQueryPairs();")
    public static native String[] queryPairs();

    /** 頁（fge-telemetry.js）が受けた RemoteDebug の要求の字を 1 件取り出す（無ければ null）。bin/fge export-web --telemetry の書き出しだけが使う。 */
    @JSBody(script = "return window.fgeTelemetry ? fgeTelemetry.take() : null;")
    public static native String telemetryTake();

    /** 取り出した要求の応答の字を頁へ返す（頁が結果の行にして機械へ送る）。 */
    @JSBody(params = {"text"}, script = "if (window.fgeTelemetry) fgeTelemetry.reply(text);")
    public static native void telemetryReply(String text);

    /** 前の要約から 1 秒たったか（たっていれば真を返し時刻を進める。字を組む前に問う）。 */
    @JSBody(script = "return window.fgeTelemetry ? fgeTelemetry.due() : false;")
    public static native boolean telemetryDue();

    /** 1 秒ごとの要約（コマ数・場面・F3 の数）の JSON の字を頁へ渡す。 */
    @JSBody(params = {"json"}, script = "if (window.fgeTelemetry) fgeTelemetry.frame(json);")
    public static native void telemetryFrame(String json);

    /** 頁の旗 shadowcache-off があるか（点光源の影の面を毎コマ全部描く。持ち越した絵と比べる時）。 */
    @JSBody(script = "return !!fgeSwitches.shadowCacheOff;")
    public static native boolean isShadowCacheOff();

    /** 頁の旗 capture:&lt;n&gt; があるか（dt を固定して撮る時）。 */
    @JSBody(script = "return fgeCaptureFrame > 0;")
    public static native boolean isFrameCapture();

    /** 頁の旗 preloadahead があるか（撮る頁でも、最初のコマの前の先作りだけを通す時）。 */
    @JSBody(script = "return !!fgeSwitches.preloadahead;")
    public static native boolean isPreloadAheadBeforeLoop();

    /** 頁の旗 capture:&lt;n&gt; の n（撮るコマ。無ければ 0）。 */
    @JSBody(script = "return fgeCaptureFrame;")
    public static native int captureFrame();

    /** 頁の旗 webgpuFail の値（prepare・canvas。無ければ空）。WebGPU から WebGL2 へ落ちる道を手で起こす時。 */
    @JSBody(script = "return fgeSwitches.webgpuFail;")
    public static native String webGpuFailMode();

    /** 頁の旗 usedAssets か net:4g があるか（使った素材の名前を記録する時。書き出しの確かめが開く）。 */
    @JSBody(script = "return fgeUsedAssets !== null || fgeNet4g;")
    public static native boolean isRecordingUsedAssets();

    /** 使った素材を記録する（kind は texture・sound・file。names は改行で区切った名前か道）。頁の旗 usedAssets でも net:4g でもなければ何もしない。 */
    @JSBody(params = {"kind", "names"}, script = "fgeNoteUsed(kind, names);")
    public static native void noteUsed(String kind, String names);

    /** 1 コマを描き終えた。頁の旗 capture:&lt;n&gt; の n コマ目なら読んでおく。 */
    @JSBody(script = "fgeFrameDrawn();")
    public static native void frameDrawn();

    /** 開発者の道具の console へ 1 行。 */
    @JSBody(params = {"line"}, script = "console.log(line);")
    public static native void log(String line);

    /** 今のその土地の時刻（1970-01-01 00:00 からの秒・小数を切り捨てた物）。時差はブラウザの Date から。 */
    @JSBody(script = "var now = Date.now(); return Math.floor((now - new Date(now).getTimezoneOffset() * 60000) / 1000);")
    public static native double localEpochSeconds();

    /** canvas の描き先の幅（画素）。CSS の大きさ × devicePixelRatio に合わせて fge-web.js が作り直す。 */
    @JSBody(script = "return fgeCanvasWidth();")
    public static native int canvasWidth();

    /** CSS px 1 つが canvas の画素の何個か（window.devicePixelRatio）。 */
    @JSBody(script = "return window.devicePixelRatio || 1;")
    public static native double devicePixelRatio();

    /** 起動の時に主な pointer が指の端末だったか（matchMedia の pointer: coarse。頁の ?fge=touch|mouse で上書き。遊んでいる間は変わらない）。 */
    @JSBody(script = "return fgeCoarseAtBoot;")
    public static native boolean isCoarsePointer();

    /** 起動の時に測った画面の短い辺（CSS px）。端末の画面と窓の短い方（分割画面・折りたたみを開いた時は窓に合わせる）。 */
    @JSBody(script = "return fgeScreenShortSide;")
    public static native double screenShortSide();

    /** 頁の ?fge=small|medium|large の値（無ければ空）。 */
    @JSBody(script = "return fgeSizeOverride;")
    public static native String sizeOverride();

    /** 縦の design を選ぶか（頁の ?fge=portrait|landscape、無ければスマホ（区分 Small）で今の画面が縦長か）。起動の時に 1 回だけ聞く。 */
    @JSBody(script = "return fgeWantsPortrait();")
    public static native boolean wantsPortrait();

    /** 縦の design の時の描き先を切り欠きの内側へ寄せて、その大きさを測る（portraitViewWidth / portraitViewHeight で読む）。 */
    @JSBody(script = "fgePreparePortraitView();")
    public static native void preparePortraitView();

    /** preparePortraitView で測った描き先の幅（CSS px）。 */
    @JSBody(script = "return fgePortraitBox.w;")
    public static native double portraitViewWidth();

    /** preparePortraitView で測った描き先の高さ（CSS px）。 */
    @JSBody(script = "return fgePortraitBox.h;")
    public static native double portraitViewHeight();

    /** 縦の design で起動する: 描き先の比（幅 ÷ 高さ）を替え、回した時に「縦にしてください」を出す。 */
    @JSBody(params = {"aspect"}, script = "fgeUsePortraitDesign(aspect);")
    public static native void usePortraitDesign(double aspect);

    /** モバイルブラウザの VirtualPad プリセットを切り替える（fgeSetTouchPreset）。 */
    @JSBody(params = {"name"}, script = "if (typeof fgeSetTouchPreset === 'function') fgeSetTouchPreset(name);")
    public static native void setTouchPreset(String name);

    /** スマホ横持ちのワイド design を使うか。 */
    @JSBody(script = "return fgeWantsLandscape();")
    public static native boolean wantsLandscape();

    /** 横持ちワイド design の基準にする画面幅（CSS px）。 */
    @JSBody(script = "return fgeLandscapeViewWidth();")
    public static native double landscapeViewWidth();

    /** 横持ちワイド design の基準にする画面高さ（CSS px）。 */
    @JSBody(script = "return fgeLandscapeViewHeight();")
    public static native double landscapeViewHeight();

    /** 横持ちワイド design で起動する: 描き先の比と仮想パッド基準 design 寸法を更新する。 */
    @JSBody(params = {"w", "h"}, script = "fgeUseLandscapeDesign(w, h);")
    public static native void useLandscapeDesign(int w, int h);

    /** canvas の描き先の高さ（画素）。 */
    @JSBody(script = "return fgeCanvasHeight();")
    public static native int canvasHeight();

    /** 全画面を頼む。ブラウザはユーザーの操作の後しか通さないので、その時でなければ fge-web.js が次のキーか pointer のイベントの中で行う。 */
    @JSBody(params = {"on"}, script = "fgeRequestFullscreen(on);")
    public static native void requestFullscreen(boolean on);

    /** 今全画面か。 */
    @JSBody(script = "return !!document.fullscreenElement;")
    public static native boolean isFullscreen();

    /** 起動の進み具合を頁のバーに出す。 */
    @JSBody(params = {"phase", "done", "total"}, script = "fgeProgressFromGame(phase, done, total);")
    public static native void progress(String phase, int done, int total);

    /** 頁が「押してよい」と言っているか（押す前に main を回さない頁はいつも真）。 */
    @JSBody(script = "return fgeTapReleased();")
    private static native boolean tapReleased();

    /** 最初のコマの描きを終えて、押されるのを待つ所に着いたと頁へ知らせる（gateAt）。 */
    @JSBody(script = "fgeGateReached();")
    private static native void gateReached();

    @JSBody(script = "fgeStarted();")
    private static native void markStarted();

    @JSBody(script = "fgeFramePresented();")
    private static native void notePresented();

    private static boolean startMarked = false;

    /**
     * ループの最初の入口（最初の pollEvents）。押す前に main を回す頁でまだ押されていなければ何もしない（最初のコマの計算と描きは押す前に済ませる）。
     * 押された後・撮る頁・?fge=tapfirst・縦の design・deferred:all の頁は、手を返さずにすぐ起動の合図（fgeStarted）を出す。
     */
    public static void started() {
        if (startMarked || !tapReleased()) return;
        markStarted();
        startMarked = true;
    }

    /**
     * 1 コマを画面へ出した（WebGL2 と WebGPU の頁のどちらも。待ちの無いコマを初めて出した時に起動の画面を外す）。
     * 最初のコマの present。押す前に main を回す頁でまだ押されていなければ、描き終えたところで押されるまで手を返しながら待つ。
     * 押した後は波紋が先に描かれるよう 1 コマ余分に待ってから起動の合図を出し、絵が出たと頁へ知らせる。
     * WhyNot: 専用の @Async を足さない — AnimationFrame.waitFrame が既に待てる。待つ口を Platform の op にもしない（押すのを待つのは頁だけの話で、実装が 1 つ）。
     * WhyNot: AnimationFrame の lastTick を戻さない — waitTick を呼ぶのは presentFrame の中のここより後だけで、待つ間は lastTick が 0 のまま。
     */
    public static void framePresented() {
        if (!startMarked) {
            gateReached();
            while (!tapReleased()) {
                AnimationFrame.waitFrame();
            }
            AnimationFrame.waitFrame();
            markStarted();
            startMarked = true;
        }
        notePresented();
    }

    /** ループを抜けた後の「おわり」の画面を出す。 */
    @JSBody(script = "fgeEnded();")
    public static native void ended();

    /** ゲームの題を頁の題に。 */
    @JSBody(params = {"title"}, script = "document.title = title;")
    public static native void setTitle(String title);

    /** canvas の上のマウスの形（CSS の cursor の値。"none" で隠す）。 */
    @JSBody(params = {"css"}, script = "fgeSetCursor(css);")
    public static native void setCursor(String css);

    /** ゲームの id（bundle.json の id。localStorage の鍵の頭に付ける）。 */
    @JSBody(script = "return fgeGameId;")
    public static native String gameId();

    /** 頁にキーボードとマウスが来ているか（ウィンドウが前・タブが表）。 */
    @JSBody(script = "return document.hasFocus() && !document.hidden;")
    public static native boolean hasFocus();

    /**
     * 入力の新しいコマへ切り替える（Platform.Window.pollEvents）。前に切り替えてから押されたキーとボタンが、次のコマの間だけ「押された」に入る。
     * WhyNot: 読んだ時に消さない — 同じコマで 2 回読む所（止めている間の入力）で、短い押しが 2 回目に偽になる。
     */
    @JSBody(script = "fgeBeginFrame();")
    public static native void beginFrame();

    /** 頁が WebGPU で描くことを頼まれているか（navigator.gpu があり、?fge=webgl2 / ?fge=gl でない時に "webgpu"・ほかは空）。頼まれた時、頁は WebGL2 の文脈を取らずに main を呼ぶ。 */
    @JSBody(script = "return fgeWantWebGpu ? 'webgpu' : '';")
    public static native String backendRequest();

    /**
     * WebGPU を使えなかった理由を console に出し、canvas の WebGL2 の文脈を取る（GL の道へ入る前に呼ぶ）。取れたら真。
     * canvas が既に webgpu の文脈を持つ時は同じ canvas から WebGL2 を取れないので、?fge= に webgl2 を足した URL で頁を開き直して偽を返す。
     */
    @JSBody(params = {"reason"}, script = "return fgeFallbackToWebGl2(reason);")
    public static native boolean initWebGl2(String reason);

    /** 頁の旗 capture:&lt;n&gt; の画素を置く（rgba は width × height × 4 バイト・下の行から。renderer は描き手の名前）。web-capture が読む。 */
    public static void publishCapture(java.nio.ByteBuffer rgba, int width, int height, String renderer) {
        java.nio.ByteBuffer whole = rgba.duplicate();
        whole.position(0).limit(width * height * 4);
        putCapture(org.teavm.jso.typedarrays.Uint8Array.fromJavaBuffer(whole), width, height, renderer);
    }

    @JSBody(params = {"rgba", "width", "height", "renderer"}, script = "fgePublishCapture(rgba, width, height, renderer);")
    private static native void putCapture(org.teavm.jso.typedarrays.Uint8Array rgba, int width, int height, String renderer);
}
