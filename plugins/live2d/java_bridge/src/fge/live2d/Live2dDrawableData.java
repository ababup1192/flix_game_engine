package fge.live2d;

/**
 * Immutable snapshot of one Live2D ArtMesh drawable after csmUpdateModel.
 * All coordinates and colors are converted to double at the native boundary.
 */
public final class Live2dDrawableData {
    public static final int FLAG_BLEND_ADDITIVE = 1 << 0;
    public static final int FLAG_BLEND_MULTIPLICATIVE = 1 << 1;
    public static final int FLAG_IS_DOUBLE_SIDED = 1 << 2;
    public static final int FLAG_IS_INVERTED_MASK = 1 << 3;
    public static final int DYN_IS_VISIBLE = 1 << 0;

    public final int index;
    public final int textureIndex;
    public final int renderOrder;
    public final int constantFlags;
    public final int dynamicFlags;
    public final double opacity;
    public final double multiplyR;
    public final double multiplyG;
    public final double multiplyB;
    public final double multiplyA;
    public final int[] maskIndices;
    public final double[] vertexX;
    public final double[] vertexY;
    public final double[] uvX;
    public final double[] uvY;
    public final int[] indices;

    public Live2dDrawableData(
            int index,
            int textureIndex,
            int renderOrder,
            int constantFlags,
            int dynamicFlags,
            double opacity,
            double multiplyR,
            double multiplyG,
            double multiplyB,
            double multiplyA,
            int[] maskIndices,
            double[] vertexX,
            double[] vertexY,
            double[] uvX,
            double[] uvY,
            int[] indices) {
        this.index = index;
        this.textureIndex = textureIndex;
        this.renderOrder = renderOrder;
        this.constantFlags = constantFlags;
        this.dynamicFlags = dynamicFlags;
        this.opacity = opacity;
        this.multiplyR = multiplyR;
        this.multiplyG = multiplyG;
        this.multiplyB = multiplyB;
        this.multiplyA = multiplyA;
        this.maskIndices = maskIndices;
        this.vertexX = vertexX;
        this.vertexY = vertexY;
        this.uvX = uvX;
        this.uvY = uvY;
        this.indices = indices;
    }

    public boolean isVisible() {
        return (dynamicFlags & DYN_IS_VISIBLE) != 0 && opacity > 0.0;
    }
}
