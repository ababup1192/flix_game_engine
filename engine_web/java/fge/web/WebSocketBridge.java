package fge.web;

import org.teavm.jso.JSBody;
import org.teavm.jso.typedarrays.Int8Array;

/** ブラウザ標準の WebSocket（バイナリ送受信）への TeaVM ブリッジ。中身は fge-web.js の fgeWs*。 */
public final class WebSocketBridge {
    private WebSocketBridge() { }

    @JSBody(params = {"url"}, script = "return fgeWsConnect(url);")
    public static native int connect(String url);

    /** 0 = Connecting, 1 = Open, 2 = Closed */
    @JSBody(params = {"id"}, script = "return fgeWsState(id);")
    public static native int state(int id);

    @JSBody(params = {"id", "bytes"}, script = "return fgeWsSend(id, bytes);")
    private static native boolean sendView(int id, Int8Array bytes);

    public static boolean send(int id, byte[] data) {
        if (data == null) return false;
        return sendView(id, Int8Array.copyFromJavaArray(data));
    }

    @JSBody(params = {"id"}, script = "return fgeWsPoll(id);")
    private static native Int8Array pollView(int id);

    public static byte[] poll(int id) {
        Int8Array view = pollView(id);
        if (view == null) return null;
        return view.copyToJavaArray();
    }

    @JSBody(params = {"id"}, script = "fgeWsClose(id);")
    public static native void close(int id);
}
