package fge.live2d.ffm;

import fge.live2d.Live2dDrawableData;
import fge.live2d.Live2dEvaluatorHandle;
import fge.live2d.Live2dMetaData;

import java.lang.foreign.Arena;
import java.lang.foreign.FunctionDescriptor;
import java.lang.foreign.Linker;
import java.lang.foreign.MemorySegment;
import java.lang.foreign.SymbolLookup;
import java.lang.foreign.ValueLayout;
import java.lang.invoke.MethodHandle;
import java.lang.ref.Cleaner;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;

/**
 * JDK 22+ Foreign Function & Memory (FFM) binding for Live2D Cubism Core native library.
 * Loads libLive2DCubismCore.dylib / .dll / .so dynamically at runtime with zero JNI build step.
 */
public final class FfmLive2dCore {
    private static final long CSM_ALIGNOF_MOC = 64L;
    private static final long CSM_ALIGNOF_MODEL = 16L;
    private static final Cleaner CLEANER = Cleaner.create();

    private static final class CoreApi {
        final Arena libArena;
        final MethodHandle csmGetVersion;
        final MethodHandle csmHasMocConsistency;
        final MethodHandle csmReviveMocInPlace;
        final MethodHandle csmGetSizeofModel;
        final MethodHandle csmInitializeModelInPlace;
        final MethodHandle csmUpdateModel;
        final MethodHandle csmGetRenderOrders;
        final MethodHandle csmReadCanvasInfo;
        final MethodHandle csmGetParameterCount;
        final MethodHandle csmGetParameterIds;
        final MethodHandle csmGetParameterMinimumValues;
        final MethodHandle csmGetParameterMaximumValues;
        final MethodHandle csmGetParameterDefaultValues;
        final MethodHandle csmGetParameterValues;
        final MethodHandle csmGetPartCount;
        final MethodHandle csmGetPartIds;
        final MethodHandle csmGetPartOpacities;
        final MethodHandle csmGetDrawableCount;
        final MethodHandle csmGetDrawableIds;
        final MethodHandle csmGetDrawableConstantFlags;
        final MethodHandle csmGetDrawableDynamicFlags;
        final MethodHandle csmGetDrawableTextureIndices;
        final MethodHandle csmGetDrawableOpacities;
        final MethodHandle csmGetDrawableMaskCounts;
        final MethodHandle csmGetDrawableMasks;
        final MethodHandle csmGetDrawableVertexCounts;
        final MethodHandle csmGetDrawableVertexPositions;
        final MethodHandle csmGetDrawableVertexUvs;
        final MethodHandle csmGetDrawableIndexCounts;
        final MethodHandle csmGetDrawableIndices;
        final MethodHandle csmGetDrawableMultiplyColors;

        CoreApi(Path libPath) {
            this.libArena = Arena.ofShared();
            SymbolLookup lookup = SymbolLookup.libraryLookup(libPath, libArena);
            Linker linker = Linker.nativeLinker();

            csmGetVersion = bind(linker, lookup, "csmGetVersion",
                    FunctionDescriptor.of(ValueLayout.JAVA_INT));
            csmHasMocConsistency = bind(linker, lookup, "csmHasMocConsistency",
                    FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS, ValueLayout.JAVA_INT));
            csmReviveMocInPlace = bind(linker, lookup, "csmReviveMocInPlace",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS, ValueLayout.JAVA_INT));
            csmGetSizeofModel = bind(linker, lookup, "csmGetSizeofModel",
                    FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS));
            csmInitializeModelInPlace = bind(linker, lookup, "csmInitializeModelInPlace",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS, ValueLayout.ADDRESS, ValueLayout.JAVA_INT));
            csmUpdateModel = bind(linker, lookup, "csmUpdateModel",
                    FunctionDescriptor.ofVoid(ValueLayout.ADDRESS));
            csmGetRenderOrders = bind(linker, lookup, "csmGetRenderOrders",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmReadCanvasInfo = bind(linker, lookup, "csmReadCanvasInfo",
                    FunctionDescriptor.ofVoid(ValueLayout.ADDRESS, ValueLayout.ADDRESS, ValueLayout.ADDRESS, ValueLayout.ADDRESS));

            csmGetParameterCount = bind(linker, lookup, "csmGetParameterCount",
                    FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS));
            csmGetParameterIds = bind(linker, lookup, "csmGetParameterIds",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetParameterMinimumValues = bind(linker, lookup, "csmGetParameterMinimumValues",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetParameterMaximumValues = bind(linker, lookup, "csmGetParameterMaximumValues",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetParameterDefaultValues = bind(linker, lookup, "csmGetParameterDefaultValues",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetParameterValues = bind(linker, lookup, "csmGetParameterValues",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));

            csmGetPartCount = bind(linker, lookup, "csmGetPartCount",
                    FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS));
            csmGetPartIds = bind(linker, lookup, "csmGetPartIds",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetPartOpacities = bind(linker, lookup, "csmGetPartOpacities",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));

            csmGetDrawableCount = bind(linker, lookup, "csmGetDrawableCount",
                    FunctionDescriptor.of(ValueLayout.JAVA_INT, ValueLayout.ADDRESS));
            csmGetDrawableIds = bind(linker, lookup, "csmGetDrawableIds",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableConstantFlags = bind(linker, lookup, "csmGetDrawableConstantFlags",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableDynamicFlags = bind(linker, lookup, "csmGetDrawableDynamicFlags",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableTextureIndices = bind(linker, lookup, "csmGetDrawableTextureIndices",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableOpacities = bind(linker, lookup, "csmGetDrawableOpacities",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableMaskCounts = bind(linker, lookup, "csmGetDrawableMaskCounts",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableMasks = bind(linker, lookup, "csmGetDrawableMasks",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableVertexCounts = bind(linker, lookup, "csmGetDrawableVertexCounts",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableVertexPositions = bind(linker, lookup, "csmGetDrawableVertexPositions",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableVertexUvs = bind(linker, lookup, "csmGetDrawableVertexUvs",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableIndexCounts = bind(linker, lookup, "csmGetDrawableIndexCounts",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableIndices = bind(linker, lookup, "csmGetDrawableIndices",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
            csmGetDrawableMultiplyColors = bind(linker, lookup, "csmGetDrawableMultiplyColors",
                    FunctionDescriptor.of(ValueLayout.ADDRESS, ValueLayout.ADDRESS));
        }

        private static MethodHandle bind(Linker linker, SymbolLookup lookup, String name, FunctionDescriptor desc) {
            MemorySegment sym = lookup.find(name)
                    .orElseThrow(() -> new IllegalStateException("Missing Cubism Core symbol: " + name));
            return linker.downcallHandle(sym, desc);
        }
    }

    private static volatile Path cachedLibPath;
    private static volatile CoreApi cachedApi;

    private static synchronized CoreApi apiFor(String libPathStr) {
        Path p = Path.of(libPathStr).toAbsolutePath().normalize();
        if (!Files.isRegularFile(p)) {
            throw new IllegalArgumentException("Cubism Core library not found: " + p);
        }
        if (cachedApi != null && p.equals(cachedLibPath)) {
            return cachedApi;
        }
        cachedApi = new CoreApi(p);
        cachedLibPath = p;
        return cachedApi;
    }

    public static Live2dEvaluatorHandle loadModel(String libPath, byte[] mocBytes) {
        if (mocBytes == null || mocBytes.length == 0) {
            throw new IllegalArgumentException("moc3 byte array is empty");
        }
        CoreApi api = apiFor(libPath);
        Arena modelArena = Arena.ofShared();
        try {
            MemorySegment mocSeg = modelArena.allocate(mocBytes.length, CSM_ALIGNOF_MOC);
            MemorySegment.copy(mocBytes, 0, mocSeg, ValueLayout.JAVA_BYTE, 0, mocBytes.length);

            int consistent = (int) api.csmHasMocConsistency.invokeExact(mocSeg, mocBytes.length);
            if (consistent == 0) {
                throw new IllegalArgumentException("moc3 consistency check failed");
            }

            MemorySegment mocPtr = (MemorySegment) api.csmReviveMocInPlace.invokeExact(mocSeg, mocBytes.length);
            if (mocPtr.address() == 0L) {
                throw new IllegalStateException("csmReviveMocInPlace returned NULL");
            }

            int modelSize = (int) api.csmGetSizeofModel.invokeExact(mocPtr);
            if (modelSize <= 0) {
                throw new IllegalStateException("csmGetSizeofModel returned " + modelSize);
            }

            MemorySegment modelSeg = modelArena.allocate(modelSize, CSM_ALIGNOF_MODEL);
            MemorySegment modelPtr = (MemorySegment) api.csmInitializeModelInPlace.invokeExact(mocPtr, modelSeg, modelSize);
            if (modelPtr.address() == 0L) {
                throw new IllegalStateException("csmInitializeModelInPlace returned NULL");
            }

            return new FfmEvaluator(api, modelArena, modelPtr);
        } catch (Throwable t) {
            modelArena.close();
            if (t instanceof RuntimeException re) throw re;
            throw new RuntimeException(t);
        }
    }

    private static String[] readCStringArray(MemorySegment ptrArrayPtr, int count) {
        String[] out = new String[count];
        if (count <= 0 || ptrArrayPtr.address() == 0L) return out;
        MemorySegment ptrArray = ptrArrayPtr.reinterpret((long) count * ValueLayout.ADDRESS.byteSize());
        for (int i = 0; i < count; i++) {
            MemorySegment strPtr = ptrArray.getAtIndex(ValueLayout.ADDRESS, i);
            out[i] = strPtr.address() == 0L ? "" : strPtr.reinterpret(1024).getString(0);
        }
        return out;
    }

    private static double[] readFloatArrayAsDouble(MemorySegment floatPtr, int count) {
        double[] out = new double[count];
        if (count <= 0 || floatPtr.address() == 0L) return out;
        MemorySegment seg = floatPtr.reinterpret((long) count * ValueLayout.JAVA_FLOAT.byteSize());
        for (int i = 0; i < count; i++) {
            out[i] = seg.getAtIndex(ValueLayout.JAVA_FLOAT, i);
        }
        return out;
    }

    private static final class ArenaCloser implements Runnable {
        private final Arena arena;
        private volatile boolean closed = false;

        ArenaCloser(Arena arena) { this.arena = arena; }

        @Override
        public synchronized void run() {
            if (!closed) {
                closed = true;
                arena.close();
            }
        }
    }

    private static final class FfmEvaluator implements Live2dEvaluatorHandle {
        private final CoreApi api;
        private final ArenaCloser closer;
        private final Cleaner.Cleanable cleanable;
        private final MemorySegment modelPtr;
        private final Live2dMetaData meta;
        private final int paramCount;
        private final int partCount;
        private final int drawableCount;
        private final float[] defaultParams;
        private final float[] defaultPartOpacities;
        private final MemorySegment paramValuesSeg;
        private final MemorySegment partOpacitiesSeg;

        // 1-entry memo cache to avoid duplicate csmUpdateModel within same frame (withPassPlan + withView) or F8 pause
        private int[] lastParamIndices;
        private double[] lastParamValues;
        private int[] lastPartIndices;
        private double[] lastPartOpacities;
        private Live2dDrawableData[] lastDrawables;
        private boolean closed = false;

        FfmEvaluator(CoreApi api, Arena modelArena, MemorySegment modelPtr) throws Throwable {
            this.api = api;
            this.closer = new ArenaCloser(modelArena);
            this.cleanable = CLEANER.register(this, closer);
            this.modelPtr = modelPtr;

            int version = (int) api.csmGetVersion.invokeExact();
            MemorySegment outSize = modelArena.allocate(8, 4);
            MemorySegment outOrigin = modelArena.allocate(8, 4);
            MemorySegment outPpu = modelArena.allocate(4, 4);
            api.csmReadCanvasInfo.invokeExact(modelPtr, outSize, outOrigin, outPpu);

            double canvasW = outSize.getAtIndex(ValueLayout.JAVA_FLOAT, 0);
            double canvasH = outSize.getAtIndex(ValueLayout.JAVA_FLOAT, 1);
            double originX = outOrigin.getAtIndex(ValueLayout.JAVA_FLOAT, 0);
            double originY = outOrigin.getAtIndex(ValueLayout.JAVA_FLOAT, 1);
            double ppu = outPpu.get(ValueLayout.JAVA_FLOAT, 0);

            this.paramCount = (int) api.csmGetParameterCount.invokeExact(modelPtr);
            String[] paramIds = readCStringArray((MemorySegment) api.csmGetParameterIds.invokeExact(modelPtr), paramCount);
            double[] paramMins = readFloatArrayAsDouble((MemorySegment) api.csmGetParameterMinimumValues.invokeExact(modelPtr), paramCount);
            double[] paramMaxs = readFloatArrayAsDouble((MemorySegment) api.csmGetParameterMaximumValues.invokeExact(modelPtr), paramCount);
            double[] paramDefs = readFloatArrayAsDouble((MemorySegment) api.csmGetParameterDefaultValues.invokeExact(modelPtr), paramCount);

            this.defaultParams = new float[paramCount];
            for (int i = 0; i < paramCount; i++) this.defaultParams[i] = (float) paramDefs[i];

            MemorySegment pvPtr = (MemorySegment) api.csmGetParameterValues.invokeExact(modelPtr);
            this.paramValuesSeg = paramCount > 0
                    ? pvPtr.reinterpret((long) paramCount * ValueLayout.JAVA_FLOAT.byteSize())
                    : MemorySegment.NULL;

            this.partCount = (int) api.csmGetPartCount.invokeExact(modelPtr);
            String[] partIds = readCStringArray((MemorySegment) api.csmGetPartIds.invokeExact(modelPtr), partCount);
            MemorySegment poPtr = (MemorySegment) api.csmGetPartOpacities.invokeExact(modelPtr);
            this.partOpacitiesSeg = partCount > 0
                    ? poPtr.reinterpret((long) partCount * ValueLayout.JAVA_FLOAT.byteSize())
                    : MemorySegment.NULL;
            this.defaultPartOpacities = new float[partCount];
            for (int i = 0; i < partCount; i++) {
                this.defaultPartOpacities[i] = partOpacitiesSeg.getAtIndex(ValueLayout.JAVA_FLOAT, i);
            }

            this.drawableCount = (int) api.csmGetDrawableCount.invokeExact(modelPtr);
            String[] drawableIds = readCStringArray((MemorySegment) api.csmGetDrawableIds.invokeExact(modelPtr), drawableCount);

            this.meta = new Live2dMetaData(
                    canvasW, canvasH, originX, originY, ppu,
                    paramIds, paramMins, paramMaxs, paramDefs,
                    partIds, drawableIds, version
            );
        }

        @Override
        public Live2dMetaData getMeta() {
            return meta;
        }

        @Override
        public synchronized Live2dDrawableData[] evaluate(
                int[] paramIndices,
                double[] paramValues,
                int[] partIndices,
                double[] partOpacities) {
            if (closed) {
                throw new IllegalStateException("Live2dEvaluatorHandle has been closed");
            }
            if (lastDrawables != null
                    && Arrays.equals(paramIndices, lastParamIndices)
                    && Arrays.equals(paramValues, lastParamValues)
                    && Arrays.equals(partIndices, lastPartIndices)
                    && Arrays.equals(partOpacities, lastPartOpacities)) {
                return lastDrawables;
            }
            try {
                // Reset all parameters & part opacities to defaults for deterministic, stateless evaluation
                if (paramCount > 0) {
                    MemorySegment.copy(defaultParams, 0, paramValuesSeg, ValueLayout.JAVA_FLOAT, 0, paramCount);
                }
                if (paramIndices != null && paramValues != null) {
                    int n = Math.min(paramIndices.length, paramValues.length);
                    for (int i = 0; i < n; i++) {
                        int idx = paramIndices[i];
                        if (idx >= 0 && idx < paramCount) {
                            paramValuesSeg.setAtIndex(ValueLayout.JAVA_FLOAT, idx, (float) paramValues[i]);
                        }
                    }
                }
                if (partCount > 0) {
                    MemorySegment.copy(defaultPartOpacities, 0, partOpacitiesSeg, ValueLayout.JAVA_FLOAT, 0, partCount);
                }
                if (partIndices != null && partOpacities != null) {
                    int n = Math.min(partIndices.length, partOpacities.length);
                    for (int i = 0; i < n; i++) {
                        int idx = partIndices[i];
                        if (idx >= 0 && idx < partCount) {
                            partOpacitiesSeg.setAtIndex(ValueLayout.JAVA_FLOAT, idx, (float) partOpacities[i]);
                        }
                    }
                }

                api.csmUpdateModel.invokeExact(modelPtr);

                Live2dDrawableData[] result = snapshotDrawables();
                this.lastParamIndices = paramIndices != null ? paramIndices.clone() : null;
                this.lastParamValues = paramValues != null ? paramValues.clone() : null;
                this.lastPartIndices = partIndices != null ? partIndices.clone() : null;
                this.lastPartOpacities = partOpacities != null ? partOpacities.clone() : null;
                this.lastDrawables = result;
                return result;
            } catch (Throwable t) {
                if (t instanceof RuntimeException re) throw re;
                throw new RuntimeException(t);
            }
        }

        private Live2dDrawableData[] snapshotDrawables() throws Throwable {
            Live2dDrawableData[] out = new Live2dDrawableData[drawableCount];
            if (drawableCount <= 0) return out;

            long intBytes = (long) drawableCount * ValueLayout.JAVA_INT.byteSize();
            long floatBytes = (long) drawableCount * ValueLayout.JAVA_FLOAT.byteSize();
            long ptrBytes = (long) drawableCount * ValueLayout.ADDRESS.byteSize();

            MemorySegment texIdxSeg = ((MemorySegment) api.csmGetDrawableTextureIndices.invokeExact(modelPtr)).reinterpret(intBytes);
            MemorySegment renderOrderSeg = ((MemorySegment) api.csmGetRenderOrders.invokeExact(modelPtr)).reinterpret(intBytes);
            MemorySegment constFlagsSeg = ((MemorySegment) api.csmGetDrawableConstantFlags.invokeExact(modelPtr)).reinterpret(drawableCount);
            MemorySegment dynFlagsSeg = ((MemorySegment) api.csmGetDrawableDynamicFlags.invokeExact(modelPtr)).reinterpret(drawableCount);
            MemorySegment opacitiesSeg = ((MemorySegment) api.csmGetDrawableOpacities.invokeExact(modelPtr)).reinterpret(floatBytes);
            MemorySegment maskCountsSeg = ((MemorySegment) api.csmGetDrawableMaskCounts.invokeExact(modelPtr)).reinterpret(intBytes);
            MemorySegment masksPtrSeg = ((MemorySegment) api.csmGetDrawableMasks.invokeExact(modelPtr)).reinterpret(ptrBytes);
            MemorySegment vtxCountsSeg = ((MemorySegment) api.csmGetDrawableVertexCounts.invokeExact(modelPtr)).reinterpret(intBytes);
            MemorySegment vtxPosPtrSeg = ((MemorySegment) api.csmGetDrawableVertexPositions.invokeExact(modelPtr)).reinterpret(ptrBytes);
            MemorySegment vtxUvPtrSeg = ((MemorySegment) api.csmGetDrawableVertexUvs.invokeExact(modelPtr)).reinterpret(ptrBytes);
            MemorySegment idxCountsSeg = ((MemorySegment) api.csmGetDrawableIndexCounts.invokeExact(modelPtr)).reinterpret(intBytes);
            MemorySegment idxPtrSeg = ((MemorySegment) api.csmGetDrawableIndices.invokeExact(modelPtr)).reinterpret(ptrBytes);
            MemorySegment mulColorPtr = (MemorySegment) api.csmGetDrawableMultiplyColors.invokeExact(modelPtr);
            MemorySegment mulColorSeg = mulColorPtr.address() != 0L
                    ? mulColorPtr.reinterpret((long) drawableCount * 4L * ValueLayout.JAVA_FLOAT.byteSize())
                    : MemorySegment.NULL;

            for (int d = 0; d < drawableCount; d++) {
                int texIdx = texIdxSeg.getAtIndex(ValueLayout.JAVA_INT, d);
                int rOrder = renderOrderSeg.getAtIndex(ValueLayout.JAVA_INT, d);
                int cFlags = Byte.toUnsignedInt(constFlagsSeg.get(ValueLayout.JAVA_BYTE, d));
                int dFlags = Byte.toUnsignedInt(dynFlagsSeg.get(ValueLayout.JAVA_BYTE, d));
                double opacity = opacitiesSeg.getAtIndex(ValueLayout.JAVA_FLOAT, d);

                double mr = 1.0, mg = 1.0, mb = 1.0, ma = 1.0;
                if (mulColorSeg.address() != 0L) {
                    long baseOff = (long) d * 4L;
                    mr = mulColorSeg.getAtIndex(ValueLayout.JAVA_FLOAT, baseOff);
                    mg = mulColorSeg.getAtIndex(ValueLayout.JAVA_FLOAT, baseOff + 1);
                    mb = mulColorSeg.getAtIndex(ValueLayout.JAVA_FLOAT, baseOff + 2);
                    ma = mulColorSeg.getAtIndex(ValueLayout.JAVA_FLOAT, baseOff + 3);
                }

                int mCount = maskCountsSeg.getAtIndex(ValueLayout.JAVA_INT, d);
                int[] masks = new int[Math.max(0, mCount)];
                if (mCount > 0) {
                    MemorySegment mPtr = masksPtrSeg.getAtIndex(ValueLayout.ADDRESS, d)
                            .reinterpret((long) mCount * ValueLayout.JAVA_INT.byteSize());
                    for (int m = 0; m < mCount; m++) {
                        masks[m] = mPtr.getAtIndex(ValueLayout.JAVA_INT, m);
                    }
                }

                int vCount = vtxCountsSeg.getAtIndex(ValueLayout.JAVA_INT, d);
                double[] vx = new double[Math.max(0, vCount)];
                double[] vy = new double[Math.max(0, vCount)];
                double[] ux = new double[Math.max(0, vCount)];
                double[] uy = new double[Math.max(0, vCount)];
                if (vCount > 0) {
                    long vBytes = (long) vCount * 2L * ValueLayout.JAVA_FLOAT.byteSize();
                    MemorySegment vp = vtxPosPtrSeg.getAtIndex(ValueLayout.ADDRESS, d).reinterpret(vBytes);
                    MemorySegment vu = vtxUvPtrSeg.getAtIndex(ValueLayout.ADDRESS, d).reinterpret(vBytes);
                    for (int v = 0; v < vCount; v++) {
                        vx[v] = vp.getAtIndex(ValueLayout.JAVA_FLOAT, (long) v * 2L);
                        vy[v] = vp.getAtIndex(ValueLayout.JAVA_FLOAT, (long) v * 2L + 1L);
                        ux[v] = vu.getAtIndex(ValueLayout.JAVA_FLOAT, (long) v * 2L);
                        uy[v] = vu.getAtIndex(ValueLayout.JAVA_FLOAT, (long) v * 2L + 1L);
                    }
                }

                int iCount = idxCountsSeg.getAtIndex(ValueLayout.JAVA_INT, d);
                int[] indices = new int[Math.max(0, iCount)];
                if (iCount > 0) {
                    MemorySegment ip = idxPtrSeg.getAtIndex(ValueLayout.ADDRESS, d)
                            .reinterpret((long) iCount * ValueLayout.JAVA_SHORT.byteSize());
                    for (int k = 0; k < iCount; k++) {
                        indices[k] = Short.toUnsignedInt(ip.getAtIndex(ValueLayout.JAVA_SHORT, k));
                    }
                }

                out[d] = new Live2dDrawableData(
                        d, texIdx, rOrder, cFlags, dFlags, opacity,
                        mr, mg, mb, ma, masks, vx, vy, ux, uy, indices
                );
            }
            return out;
        }

        @Override
        public synchronized void close() {
            if (!closed) {
                closed = true;
                lastDrawables = null;
                cleanable.clean();
            }
        }
    }
}
