package fge.live2d;

/**
 * Immutable metadata extracted once when a Live2D .moc3 model is loaded.
 * All floating-point fields are double to match Flix_GE's Float64 public API convention.
 */
public final class Live2dMetaData {
    public final double canvasWidth;
    public final double canvasHeight;
    public final double canvasOriginX;
    public final double canvasOriginY;
    public final double pixelsPerUnit;

    public final String[] parameterIds;
    public final double[] parameterMinValues;
    public final double[] parameterMaxValues;
    public final double[] parameterDefaultValues;

    public final String[] partIds;
    public final String[] drawableIds;
    public final int coreVersion;

    public Live2dMetaData(
            double canvasWidth, double canvasHeight,
            double canvasOriginX, double canvasOriginY,
            double pixelsPerUnit,
            String[] parameterIds,
            double[] parameterMinValues,
            double[] parameterMaxValues,
            double[] parameterDefaultValues,
            String[] partIds,
            String[] drawableIds,
            int coreVersion) {
        this.canvasWidth = canvasWidth;
        this.canvasHeight = canvasHeight;
        this.canvasOriginX = canvasOriginX;
        this.canvasOriginY = canvasOriginY;
        this.pixelsPerUnit = pixelsPerUnit;
        this.parameterIds = parameterIds;
        this.parameterMinValues = parameterMinValues;
        this.parameterMaxValues = parameterMaxValues;
        this.parameterDefaultValues = parameterDefaultValues;
        this.partIds = partIds;
        this.drawableIds = drawableIds;
        this.coreVersion = coreVersion;
    }
}
