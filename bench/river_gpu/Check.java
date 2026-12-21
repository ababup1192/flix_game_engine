import fge.webgpu.*;
import fge.webgpu.dawn.DawnWebGpu;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.*;
import java.util.Arrays;

public class Check {
    static float[] frame(WebGpu gpu, ComputeGrid2D g,int w,int h,double time,boolean changed) {
        return frame(gpu,g,w,h,time,changed,new double[0]);
    }
    static float[] frame(WebGpu gpu,ComputeGrid2D g,int w,int h,double time,boolean changed,double[] inputs) {
        var e=gpu.createCommandEncoder("river");
        if(g.needsUpdate(time)!=changed || g.encode(e,time,inputs)!=changed || g.needsUpdate(time))
            throw new AssertionError("tick");
        int stride=(w*8+255)&~255, size=stride*h;
        var b=gpu.createBuffer("read",size,BufferUsage.MAP_READ|BufferUsage.COPY_DST);
        e.copyTextureToBuffer(g.output(),0,0,0,w,h,b,0,stride);
        gpu.submit(e.finish());
        g.afterSubmit();
        var bytes=ByteBuffer.allocateDirect(size).order(ByteOrder.LITTLE_ENDIAN);
        gpu.readBuffer(b,0,size,bytes);
        b.destroy();
        if(gpu.errorCount()!=0)throw new AssertionError(gpu.lastError());
        float[] out=new float[w*h*4];
        for(int i=0;i<out.length;i++){
            out[i]=Float.float16ToFloat(bytes.getShort(i/(w*4)*stride+i%(w*4)*2));
            if(!Float.isFinite(out[i]))throw new AssertionError(i);
        }
        return out;
    }
    // Verify aeration on both rock shoulders and a relatively clear upstream reach.
    static void checkFoam(float[] frame) {
        int left=0, right=0, upstream=0, submerged=0, shear=0;
        float midPeak=0, spreadPeak=0, spreadMin=1;
        for(int i=0;i<frame.length/4;i++){
            if(i%768>=256)continue;
            float foam=frame[4*i+1];
            if(foam<0 || foam>1)throw new AssertionError("foam range");
            int aux=4*(i+256);
            midPeak=Math.max(midPeak,frame[aux+4*256]);
            float spread=frame[aux+4*256+2];
            spreadPeak=Math.max(spreadPeak,spread);
            spreadMin=Math.min(spreadMin,spread);
            float air=frame[aux], churn=frame[aux+1];
            if(air<0 || air>1 || churn<0 || churn>1)throw new AssertionError("auxiliary range");
            if(air>.12 && foam<.08)submerged++;
            if(churn>.3 && Math.abs(frame[aux+2])>.1)shear++;
            if(foam<.25)continue;
            double x=(i%256+.5)/32-4, z=(i/768+.5)/32-3;
            if(Math.abs(Math.hypot(x+1.8,z-2)-.68)<.24)left++;
            if(Math.abs(Math.hypot(x-2.1,z-4)-.8)<.24)right++;
            if(z < -2.2)upstream++;
        }
        System.out.printf("foam cells left=%d right=%d upstream=%d%n",left,right,upstream);
        System.out.printf("air below clear surface=%d lateral flow=%d%n",submerged,shear);
        if(midPeak<=1 || midPeak>5)throw new AssertionError("mid-depth flux");
        System.out.printf("wave curvature range %.4f..%.4f%n",spreadMin,spreadPeak);
        if(spreadMin<0 || spreadPeak>1 || spreadPeak-spreadMin<.1f)throw new AssertionError("wave curvature");
        if(submerged<20 || shear<20)throw new AssertionError("air and shear");
        if(left<100 || right<100 || upstream>20)throw new AssertionError("foam placement");
    }
    static void checkChannel(WebGpu gpu,String step,String resolve,Path source)throws Exception {
        var image=javax.imageio.ImageIO.read(source.toFile());
        int w=image.getWidth(),h=image.getHeight();
        if(w!=2560 || h!=1408)throw new AssertionError("expected four 640x1408 fields");
        var input=ByteBuffer.allocateDirect(w*h*4).order(ByteOrder.LITTLE_ENDIAN);
        for(int y=0;y<h;y++)for(int x=0;x<w;x++)input.putInt(image.getRGB(x,y));
        input.flip();
        try(var grid=new ComputeGrid2D(gpu,w,h,150,step,resolve,.68,1,1,input)){
            float[] a=frame(gpu,grid,w,h,2,true);
            int dry=0,wet=0,white=0,chromatic=0,hdr=0;double vz=0,side=0;float min=2,max=0,peak=0;
            for(int y=0;y<h;y++)for(int x=0;x<640;x++){
                int i=4*(y*w+x),j=i+4*640,k=j+4*640;
                int rgb=k+4*640;
                if(a[rgb+2]>1)hdr++;
                if(Math.abs(a[rgb]-a[rgb+1])>.04)chromatic++;
                float sky=a[k+3];
                min=Math.min(min,sky);max=Math.max(max,sky);
                if(((image.getRGB(x,y)>>16)&255)>232){
                    dry++;
                    if(Math.abs(a[i])>.0001||a[i+1]>.001)throw new AssertionError("solid");
                }else if(Math.abs(x-320)<120){
                    wet++;
                    side+=Math.abs(a[j+2]);vz+=.68+a[j+3];
                    if(a[i+1]>.25)white++;
                    peak=Math.max(peak,Math.abs(a[i]));
                }
            }
            System.out.printf("dry=%d wet=%d foam=%d peak=%.4f sky=%.3f..%.3f lateral=%.3f downstream=%.3f%n",
                dry,wet,white,peak,min,max,side/wet,vz/wet);
            System.out.printf("environment hdr=%d chromatic=%d%n",hdr,chromatic);
            if(hdr<100||chromatic<100)throw new AssertionError("HDR environment");
            if(dry==0||wet==0||white==0||min>.1||max<1||side<.001*wet||vz<.3*wet||peak>.11)
                throw new AssertionError("channel");
        }
    }
    static void checkVisibility(WebGpu gpu,Path dir)throws Exception {
        String step=Files.readString(dir.resolve("step.wgsl"));
        String resolve=Files.readString(dir.resolve("resolve.wgsl"));
        var image=javax.imageio.ImageIO.read(dir.resolve("channel.png").toFile());
        int w=image.getWidth(),h=image.getHeight(),n=w/4;
        var input=ByteBuffer.allocateDirect(w*h*4).order(ByteOrder.LITTLE_ENDIAN);
        for(int y=0;y<h;y++)for(int x=0;x<w;x++)input.putInt(image.getRGB(x,y));
        input.flip();
        String marker="// fge:dispatch-columns=4\n";
        if(!step.startsWith(marker)||!resolve.startsWith(marker))throw new AssertionError("dispatch marker");
        double[] hidden=new double[32];
        for(int i:new int[]{0,16}){
            hidden[i]=hidden[i+5]=hidden[i+10]=hidden[i+15]=1;
            hidden[i+12]=100;
        }
        double[] mirrorOnly=hidden.clone();
        mirrorOnly[28]=0;
        try(var reference=new ComputeGrid2D(gpu,w,h,90,step.substring(marker.length()),resolve.substring(marker.length()),1,1,1,input.duplicate());
            var grid=new ComputeGrid2D(gpu,w,h,90,step,resolve,1,1,1,input.duplicate())) {
            int probe=4*(w*(h/2)+n/2);
            for(int i=0;i<4;i++){
                double t=i/90.;
                var all=frame(gpu,reference,w,h,t,true);
                var actual=frame(gpu,grid,w,h,t,true,i==1?hidden:i==2?mirrorOnly:new double[0]);
                if(i==0||i==3){
                    if(!Arrays.equals(all,actual))throw new AssertionError("dispatch or stale inputs");
                }else{
                    if(all[probe+2]<=0 || actual[probe+2]!=(i==1?0:all[probe+2]))throw new AssertionError("view union");
                    for(int y=0;y<h;y++)for(int x=0;x<n;x++){
                        int p=4*(w*y+x);
                        if(all[p]!=actual[p] || all[p+4*n+2]!=actual[p+4*n+2] || all[p+12*n+3]!=actual[p+12*n+3])
                            throw new AssertionError("height or flow lost");
                    }
                }
            }
        }
        System.out.println("grid: full, outside both views, mirror only, restored inputs OK");
    }
    public static void main(String[] args)throws Exception{
        var dir=Path.of("bench/river_gpu");
        var step=Files.readString(dir.resolve("step.wgsl"));
        var resolve=Files.readString(dir.resolve("resolve.wgsl"));
        var gpu=DawnWebGpu.open("");
        try {
            if(System.getenv("RIVER_VISIBILITY")!=null) checkVisibility(gpu,Path.of(System.getenv("RIVER_VISIBILITY")));
            if(System.getenv("RIVER_CHANNEL")!=null) checkChannel(gpu,step,resolve,Path.of(System.getenv("RIVER_CHANNEL")));
            try(var still=new ComputeGrid2D(gpu,768,384,90,step,resolve,0,1,0)){
                var initial=frame(gpu,still,768,384,0,true);
                if(!Arrays.equals(initial,frame(gpu,still,768,384,1,true)))throw new AssertionError("still water");
            }
            for(int w:new int[]{39,768}){
                int h=w==39?9:384;
                try(var g=new ComputeGrid2D(gpu,w,h,90,step,resolve,.68,1,1)){
                    var zero=frame(gpu,g,w,h,0,true);
                    var odd=frame(gpu,g,w,h,1./90,true);
                    if(Arrays.equals(odd,zero))throw new AssertionError("odd");
                    var out=frame(gpu,g,w,h,2,true);
                    if(!Arrays.equals(out,frame(gpu,g,w,h,2,false)) ||
                       !Arrays.equals(zero,frame(gpu,g,w,h,0,true)))throw new AssertionError("reset");
                    if(!Arrays.equals(odd,frame(gpu,g,w,h,1./90,true)))throw new AssertionError("odd replay");
                    for(int i=1;i<5;i++)frame(gpu,g,w,h,i*.4,true);
                    if(!Arrays.equals(out,frame(gpu,g,w,h,2,true)))throw new AssertionError("replay");
                    if(w==768){
                        checkFoam(out);
                        try(var noFish=new ComputeGrid2D(gpu,w,h,90,step,resolve,.68,1,0)){
                            var reference=frame(gpu,noFish,w,h,2,true);
                            for(double z:new double[]{0,.68,1.05}){
                                float diff=0;
                                for(int y=(int)((z+2.85)*32);y<(z+3.15)*32;y++)
                                    for(int x=80;x<192;x++){
                                        int pos=4*(w*y+x);
                                        diff=Math.max(diff,Math.abs(out[pos]-reference[pos]));
                                    }
                                if(diff<.0001)throw new AssertionError("no wake near "+z);
                            }
                        }
                    }
                    float[] peak=new float[4];
                    for(int i=0;i<out.length;i++)if(i/4%w<w/3)peak[i%4]=Math.max(peak[i%4],Math.abs(out[i]));
                    System.out.println(w+" "+Arrays.toString(peak));
                    if(w==768 && (peak[0]<=0 || peak[1]<=0 || peak[2]<=1 || peak[3]<=1))throw new AssertionError();
                }
            }
        } finally {gpu.destroy();}
    }
}
