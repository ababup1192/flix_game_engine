package fge.live2d;

/**
 * Thread-safe, effectively stateless Live2D model evaluator.
 * Each evaluate() resets parameters/part opacities to defaults, applies overrides,
 * runs csmUpdateModel, and returns an immutable snapshot of drawables.
 */
public interface Live2dEvaluatorHandle extends AutoCloseable {
    Live2dMetaData getMeta();

    Live2dDrawableData[] evaluate(
            int[] paramIndices,
            double[] paramValues,
            int[] partIndices,
            double[] partOpacities);

    @Override
    void close();
}
