package fge.webgpu;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** createBindGroupLayout に渡す項目の並び。項目を足す関数は自分を返す（つないで書く）。 */
public final class BindGroupLayoutDesc {
    /** 項目の種類。 */
    public enum Kind { BUFFER, TEXTURE, SAMPLER, STORAGE_RGBA16_WRITE }

    /** 1 項目。種類に合わない欄は null。 */
    public static final class Entry {
        public final int binding;
        public final int visibility;
        public final Kind kind;
        public final BufferBindingType bufferType;
        public final TextureSampleType sampleType;
        public final SamplerBindingType samplerType;
        /** BUFFER の時だけ意味がある。真なら setBindGroup の dynamicOffsets で位置を足す。 */
        public final boolean hasDynamicOffset;
        /** TEXTURE の時だけ意味がある。真なら標本つきの texture（WGSL の texture_multisampled_2d・texture_depth_multisampled_2d）を束ねる。 */
        public final boolean multisampled;
        /** TEXTURE の時だけ意味がある。真なら 2d-array の view（WGSL の texture_depth_2d_array など）を束ねる。 */
        public final boolean arrayView;

        Entry(int binding, int visibility, Kind kind, BufferBindingType bufferType,
              TextureSampleType sampleType, SamplerBindingType samplerType, boolean hasDynamicOffset, boolean multisampled, boolean arrayView) {
            this.binding = binding;
            this.visibility = visibility;
            this.kind = kind;
            this.bufferType = bufferType;
            this.sampleType = sampleType;
            this.samplerType = samplerType;
            this.hasDynamicOffset = hasDynamicOffset;
            this.multisampled = multisampled;
            this.arrayView = arrayView;
        }
    }

    private final String label;
    private final List<Entry> entries = new ArrayList<>();

    public BindGroupLayoutDesc(String label) { this.label = label; }

    /** visibility は ShaderStage の旗。 */
    public BindGroupLayoutDesc buffer(int binding, int visibility, BufferBindingType type) {
        entries.add(new Entry(binding, visibility, Kind.BUFFER, type, null, null, false, false, false));
        return this;
    }

    /** buffer と同じ。位置は setBindGroup の dynamicOffsets で描くたびに渡す（group を位置ごとに作らない）。 */
    public BindGroupLayoutDesc dynamicBuffer(int binding, int visibility, BufferBindingType type) {
        entries.add(new Entry(binding, visibility, Kind.BUFFER, type, null, null, true, false, false));
        return this;
    }

    public BindGroupLayoutDesc texture(int binding, int visibility, TextureSampleType sampleType) {
        entries.add(new Entry(binding, visibility, Kind.TEXTURE, null, sampleType, null, false, false, false));
        return this;
    }

    /** texture と同じで、2d-array の view を束ねる項目。 */
    public BindGroupLayoutDesc textureArray(int binding, int visibility, TextureSampleType sampleType) {
        entries.add(new Entry(binding, visibility, Kind.TEXTURE, null, sampleType, null, false, false, true));
        return this;
    }

    /** texture と同じで、標本つきの texture を束ねる項目（標本の数は束ねる texture が決める）。 */
    public BindGroupLayoutDesc multisampledTexture(int binding, int visibility, TextureSampleType sampleType) {
        entries.add(new Entry(binding, visibility, Kind.TEXTURE, null, sampleType, null, false, true, false));
        return this;
    }

    public BindGroupLayoutDesc storageRgba16Write(int binding) {
        entries.add(new Entry(binding, ShaderStage.COMPUTE, Kind.STORAGE_RGBA16_WRITE, null, null, null, false, false, false));
        return this;
    }

    public BindGroupLayoutDesc sampler(int binding, int visibility, SamplerBindingType type) {
        entries.add(new Entry(binding, visibility, Kind.SAMPLER, null, null, type, false, false, false));
        return this;
    }

    public String label() { return label; }

    public List<Entry> entries() { return Collections.unmodifiableList(entries); }
}
