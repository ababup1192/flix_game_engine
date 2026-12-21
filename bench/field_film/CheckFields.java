import fge.webgpu.*;
import fge.webgpu.dawn.DawnWebGpu;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;

/** 奇数解像度で端まで検査する。比較する2枚では時刻とカメラを固定する。 */
public final class CheckFields {
    static final int W=257,H=145,STRIDE=(W*8+255)&~255,BYTES=H*STRIDE;
    static byte[] sample(WebGpu gpu,ComputeGrid2D grid,Buffer read,double t,double[] controls) {
        var enc=gpu.createCommandEncoder("weather check");
        if(!grid.encode(enc,t,controls)) throw new AssertionError("missing tick");
        enc.copyTextureToBuffer(grid.output(),0,0,0,W,H,read,0,STRIDE);
        gpu.submit(enc.finish());
        grid.afterSubmit();
        var data=ByteBuffer.allocateDirect(BYTES).order(ByteOrder.LITTLE_ENDIAN);
        gpu.readBuffer(read,0,BYTES,data);
        if(gpu.errorCount()!=0) throw new AssertionError(gpu.lastError());
        byte[] rgb=new byte[3*W*H];
        for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
            int p=STRIDE*y+8*x;
            if(Float.float16ToFloat(data.getShort(p+6))!=1) throw new AssertionError("missing pixel");
            for(int i=0;i<3;i++){
                float v=Float.float16ToFloat(data.getShort(p+2*i));
                if(!Float.isFinite(v)) throw new AssertionError("invalid pixel");
                rgb[3*(y*W+x)+i]=(byte)Math.round(Math.clamp(v,0f,1f)*255);
            }
        }
        return rgb;
    }
    // Expose the foam alone so camera motion and sky colour cannot mask a history reset.
    static byte[] foam(WebGpu gpu, Buffer read, String step, int hz) {
        String probe="""
            @group(0) @binding(0) var src: texture_2d<f32>;
            @group(0) @binding(1) var dst: texture_storage_2d<rgba16float,write>;
            @compute @workgroup_size(8,8) fn main(@builtin(global_invocation_id) i:vec3u){
                if(any(i.xy>=textureDimensions(src))){return;}
                let f=textureLoad(src,i.xy,0).a;
                textureStore(dst,i.xy,vec4f(vec3f(max(f,0.)),1.));
            }
            """;
        try(var grid=new ComputeGrid2D(gpu,W,H,hz,step,probe,1,1,1)){
            var controls=Weather.at(0,false,4);
            var initial=sample(gpu,grid,read,0,controls);
            var before=sample(gpu,grid,read,1.-1./hz,controls);
            var after=sample(gpu,grid,read,1,controls);
            int total=0, change=0, trail=0;
            for(int y=0;y<H;y++) for(int x=0;x<W;x++){
                int i=3*(y*W+x);
                int v=Byte.toUnsignedInt(after[i]);
                total+=v;
                change+=Math.abs(v-Byte.toUnsignedInt(before[i]));
                double z=1+12.*(x+.5)/W, lateral=5.5*((y+.5)/H-.5);
                if(z>4 && z<5 && lateral>-.75 && lateral<-.15 && v>40) trail++;
            }
            if(trail<20 || change>.12*total) throw new AssertionError("foam discontinuity "+trail+" "+change+"/"+total);
            if(!Arrays.equals(initial,sample(gpu,grid,read,0,controls))) throw new AssertionError("foam rewind");
            sample(gpu,grid,read,1./hz,Weather.at(0,true,0));
            var switched=sample(gpu,grid,read,2./hz,controls);
            try(var fresh=new ComputeGrid2D(gpu,W,H,hz/2,step,probe,1,1,1)){
                sample(gpu,fresh,read,0,Weather.at(0,false,0));
                if(!Arrays.equals(switched,sample(gpu,fresh,read,2./hz,controls))) throw new AssertionError("foam style leak");
            }
            System.out.printf("valley %d Hz foam trail=%d change=%.2f%%, rewind and style switch OK%n",hz,trail,100.*change/total);
            return after;
        }
    }

    static void checkFoam(WebGpu gpu, Buffer read, String step) {
        var a=foam(gpu,read,step,60);
        var b=foam(gpu,read,step,120);
        int change=0, total=0;
        for(int i=0;i<a.length;i+=3){
            total+=Byte.toUnsignedInt(a[i]);
            change+=Math.abs(Byte.toUnsignedInt(a[i])-Byte.toUnsignedInt(b[i]));
        }
        if(change>.15*total) throw new AssertionError("foam rate "+change+"/"+total);
        System.out.printf("valley foam 60/120 Hz relative difference %.2f%%%n",100.*change/total);
    }

    public static void main(String[] args) throws Exception {
        var gpu=DawnWebGpu.open("");
        var read=gpu.createBuffer("test",BYTES,BufferUsage.MAP_READ|BufferUsage.COPY_DST);
        try {
            for(int i=1;i<args.length;i++){
                String key=args[i];
                Path dir=Path.of(args[0],key);
                String step=Files.readString(dir.resolve("step.wgsl")), resolve=Files.readString(dir.resolve("resolve.wgsl"));
                if(key.equals("valley")) checkFoam(gpu,read,step);
                for(int style:new int[]{0,4}) for(boolean fast:new boolean[]{false,true}) {
                    try(var grid=new ComputeGrid2D(gpu,W,H,1,step,resolve,1,1,1)) {
                        var a=Weather.at(0,fast,style);
                        var b=a.clone();
                        switch(key){
                            case "lava","sparks" -> b[20]=0;
                            case "meadow","valley" -> b[4]=-8;
                            case "sky" -> b[12]=0;
                            case "glass" -> b[22]=1;
                            default -> throw new IllegalArgumentException(key);
                        }
                        var base=sample(gpu,grid,read,0,a);
                        sample(gpu,grid,read,1,a);
                        var other=sample(gpu,grid,read,0,b);
                        int diff=0;
                        for(int x=0;x<base.length;x+=3)
                            if(base[x]!=other[x] || base[x+1]!=other[x+1] || base[x+2]!=other[x+2]) diff++;
                        if(diff==0) throw new AssertionError(key+" ignored change");
                        sample(gpu,grid,read,1,b);
                        if(!Arrays.equals(base,sample(gpu,grid,read,0,a))) throw new AssertionError(key+" stale history");
                        System.out.printf("%s style=%d %s %d/%d changed, rewind OK%n",key,style,fast?"fast":"high",diff,W*H);
                    }
                }
            }
        } finally {read.destroy();gpu.destroy();}
    }
}
