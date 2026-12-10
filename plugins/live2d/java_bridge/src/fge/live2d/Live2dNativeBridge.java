package fge.live2d;

import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;

/**
 * Java 17-compatible reflection bridge into the JDK 22+ FFM implementation.
 * WhyNot direct import: keeps Flix check / compile safe even on JRE 21 environments
 * by catching UnsupportedClassVersionError at load time and surfacing a clear error string.
 */
public final class Live2dNativeBridge {
    private static final String FFM_CLASS = "fge.live2d.ffm.FfmLive2dCore";

    public static final class LoadResult {
        public final Live2dEvaluatorHandle handle;
        public final String error;

        private LoadResult(Live2dEvaluatorHandle handle, String error) {
            this.handle = handle;
            this.error = error;
        }

        public static LoadResult ok(Live2dEvaluatorHandle handle) {
            return new LoadResult(handle, null);
        }

        public static LoadResult err(String error) {
            return new LoadResult(null, error);
        }
    }

    public static LoadResult loadDesktop(String libPath, byte[] mocBytes) {
        int feature = Runtime.version().feature();
        if (feature < 22) {
            return LoadResult.err("Live2D Desktop FFM requires JDK 22 or newer (current: JDK " + feature + ")");
        }
        try {
            Class<?> cls = Class.forName(FFM_CLASS);
            Method m = cls.getMethod("loadModel", String.class, byte[].class);
            Live2dEvaluatorHandle h = (Live2dEvaluatorHandle) m.invoke(null, libPath, mocBytes);
            return LoadResult.ok(h);
        } catch (UnsupportedClassVersionError e) {
            return LoadResult.err("Live2D Desktop FFM requires JDK 22 or newer: " + e.getMessage());
        } catch (ClassNotFoundException e) {
            return LoadResult.err("fge-live2d-ffm.jar is not on the classpath: " + e.getMessage());
        } catch (InvocationTargetException e) {
            Throwable cause = e.getCause() != null ? e.getCause() : e;
            return LoadResult.err("Live2D Core load failed: " + cause.getMessage());
        } catch (Throwable t) {
            return LoadResult.err("Live2D Desktop FFM error: " + t.toString());
        }
    }
}
