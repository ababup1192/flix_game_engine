import fge.webgpu.ComputeGrid2D;
import fge.webgpu.dawn.DawnWebGpu;
import java.awt.image.BufferedImage;
import java.nio.file.*;
import javax.imageio.ImageIO;

public class Bake {
    static int channel(double v){return (int)Math.round(Math.clamp(v,0,1)*255);}
    public static void main(String[] args)throws Exception {
        var dir=Path.of("bench/river_gpu");
        var gpu=DawnWebGpu.open("");
        var img=new BufferedImage(2048,3072,BufferedImage.TYPE_INT_RGB);
        var start=new float[16][];
        try(var g=new ComputeGrid2D(gpu,768,384,90,Files.readString(dir.resolve("step.wgsl")),
            Files.readString(dir.resolve("resolve.wgsl")),.68,1,0)){
            for(int k=0;k<80;k++){
                var f=Check.frame(gpu,g,768,384,2+k/15.,true);
                if(k<16){start[k]=f;continue;}
                if(k>=64){
                    double t=(k-64)/16.;
                    t=t*t*(3-2*t);
                    for(int j=0;j<f.length;j++)f[j]+=(start[k-64][j]-f[j])*t;
                }
                for(int j=0;j<f.length;j+=4){
                    if(j/4%768>=256)continue;
                    int x=j/4%256+(k%8)*256,y=j/3072+(k-16)/8*384;
                    img.setRGB(x,y,(channel(.5+f[j]*7)<<16)|(channel(f[j+1])<<8)|channel((f[j+3]-1)*.33));
                }
            }
            ImageIO.write(img,"png",Path.of(args[0]).toFile());
        }finally{gpu.destroy();}
    }
}
