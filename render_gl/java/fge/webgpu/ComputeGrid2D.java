package fge.webgpu;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;

/** 8×8 の WGSL kernel を固定刻みで実行。出力は材質の bind group に保持できる。 */
public final class ComputeGrid2D implements AutoCloseable {
    private final WebGpu gpu;
    private final int width, height, hz;
    private final float a,b,c;
    private final Texture[] state = new Texture[2];
    private Texture result, input;
    private BindGroupLayout layout;
    private ComputePipeline step, resolve;
    private int tick = -1;
    private boolean closed;
    private static final int COUNT = 64, STRIDE = 256;
    private static final double[] EMPTY = new double[0];
    private static final int EXTRA_VALUES = STRIDE / Float.BYTES - 4;
    private final ArrayList<Page> pages = new ArrayList<>();
    private int used;

    // 同一 submit 内で既に積んだ計算の時刻を上書きしない。
    private final class Page {
        final Buffer buffer = gpu.createBuffer("grid times", COUNT * STRIDE, BufferUsage.UNIFORM | BufferUsage.COPY_DST);
        final BindGroup[][] groups = new BindGroup[4][COUNT];
        BindGroup group(int src, int slot, boolean output) {
            int row = src + (output ? 2 : 0);
            if (groups[row][slot] == null)
                groups[row][slot] = gpu.createBindGroup(new BindGroupDesc("grid",layout)
                    .textureView(0,state[src].defaultView())
                    .textureView(1,(output ? result : state[1-src]).defaultView())
                    .buffer(2,buffer,slot*STRIDE,STRIDE).textureView(3,input.defaultView()));
            return groups[row][slot];
        }
        void release() {
            for (BindGroup[] row : groups) for (BindGroup group : row) if (group != null) group.release();
            buffer.destroy();
        }
    }

    public ComputeGrid2D(WebGpu gpu, int width, int height, int hz, String kernel, String project,
                         double a, double b, double c) {
        this(gpu,width,height,hz,kernel,project,a,b,c,null);
    }
    public ComputeGrid2D(WebGpu gpu, int width, int height, int hz, String kernel, String project,
                         double a, double b, double c, ByteBuffer bgra) {
        if (width < 1 || height < 1 || hz < 1 || hz > 1000) throw new IllegalArgumentException("grid size or frequency");
        this.gpu=gpu; this.width=width; this.height=height; this.hz=hz;
        this.a=(float)a; this.b=(float)b; this.c=(float)c;
        try {
            layout=gpu.createBindGroupLayout(new BindGroupLayoutDesc("grid")
                .texture(0,ShaderStage.COMPUTE,TextureSampleType.FLOAT).storageRgba16Write(1)
                .buffer(2,ShaderStage.COMPUTE,BufferBindingType.UNIFORM)
                .texture(3,ShaderStage.COMPUTE,TextureSampleType.FLOAT));
            int w=bgra==null?1:width, h=bgra==null?1:height;
            input=gpu.createTexture("grid source",w,h,TextureFormat.BGRA8_UNORM,
                TextureUsage.TEXTURE_BINDING|TextureUsage.COPY_DST,1,1);
            if (bgra!=null) gpu.writeTexture(input,0,0,0,w,h,bgra,0,w*4);
            step=pipeline("step",kernel);
            resolve=pipeline("resolve",project);
            state[0]=texture(); state[1]=texture(); result=texture();
        } catch (RuntimeException e) { close(); throw e; }
    }
    private Texture texture() {
        return gpu.createTexture("grid",width,height,TextureFormat.RGBA16_FLOAT,
            TextureUsage.STORAGE_BINDING|TextureUsage.TEXTURE_BINDING|TextureUsage.COPY_SRC,1,1);
    }
    private ComputePipeline pipeline(String label,String source) {
        ShaderModule m=gpu.createShaderModule(label,source);
        try { return gpu.createComputePipeline(new ComputePipelineDesc(label).bindGroupLayout(layout).compute(m,"main")); }
        finally { m.release(); }
    }

    public Texture output() { return result; }
    public int currentTick() { return tick; }

    // 時刻0の呼び出しは初期化。kernel は履歴を読まず全セルを初期値に戻す。
    public boolean encode(CommandEncoder encoder,double seconds) {
        return encode(encoder,seconds,EMPTY);
    }

    /** binding 2 の先頭は従来の vec4f(time,a,b,c)、残りは最大 15 個の vec4f。 */
    public boolean encode(CommandEncoder encoder,double seconds,double[] inputs) {
        if (closed) throw new IllegalStateException("closed grid");
        if (inputs.length > EXTRA_VALUES) throw new IllegalArgumentException("grid uniform limit");
        for (double inputValue : inputs)
            if (!Float.isFinite((float)inputValue)) throw new IllegalArgumentException("grid uniform must fit f32");
        if (!Double.isFinite(seconds) || seconds*hz >= Integer.MAX_VALUE) throw new IllegalArgumentException("grid time");
        int target=(int)Math.floor(Math.max(0,seconds)*hz+1e-7);
        if (target==tick) return false;
        if (target<tick) tick=-1;
        // Late activation or a long seek: start with the kernel's reset tick,
        // then simulate the last second at its actual scene time. Normal playback
        // and seeks within the original budget still run every step.
        boolean restart=(long)target-tick>4096;
        if (restart) tick=target-hz-1;
        ComputePass pass=encoder.beginComputePass("grid",null,0,0);
        try {
            pass.setPipeline(step);
            while (tick<target) {
                int pageIndex=used/COUNT, first=used%COUNT;
                if (pageIndex==pages.size()) pages.add(new Page());
                Page page=pages.get(pageIndex);
                int n=Math.min(COUNT-first,target-tick);
                // 入力が短くなった時に、再利用するスロットの末尾に以前の値を残さない。
                ByteBuffer bytes=ByteBuffer.allocateDirect(n*STRIDE).order(ByteOrder.LITTLE_ENDIAN);
                for(int j=0;j<n;j++) {
                    bytes.position(j*STRIDE);
                    bytes.putFloat(restart && j==0 ? 0f : (float)(tick+1+j)/hz).putFloat(a).putFloat(b).putFloat(c);
                    for (double inputValue : inputs) bytes.putFloat((float)inputValue);
                }
                restart=false;
                bytes.rewind();
                gpu.writeBuffer(page.buffer,first*STRIDE,bytes,0,bytes.capacity());
                for(int j=0;j<n;j++) {
                    pass.setBindGroup(0,page.group(tick&1,first+j,false));
                    pass.dispatchWorkgroups((width+7)/8,(height+7)/8,1);
                    tick++; used++;
                }
            }
            pass.setPipeline(resolve);
            pass.setBindGroup(0,pages.get((used-1)/COUNT).group(tick&1,(used-1)%COUNT,true));
            pass.dispatchWorkgroups((width+7)/8,(height+7)/8,1);
        } finally { pass.end(); }
        return true;
    }
    public void afterSubmit() {
        used=0;
        while(pages.size()>1) pages.remove(pages.size()-1).release();
    }
    @Override public void close() {
        if (closed) return;
        closed=true;
        for(Page page:pages) page.release();
        pages.clear();
        if (step!=null) step.release();
        if (resolve!=null) resolve.release();
        if (layout!=null) layout.release();
        for(Texture t:state) if(t!=null)t.destroy();
        if(result!=null)result.destroy();
        if(input!=null)input.destroy();
    }
}
