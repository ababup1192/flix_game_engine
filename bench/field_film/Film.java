import fge.webgpu.*;
import fge.webgpu.dawn.DawnWebGpu;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.*;
import java.awt.*;
import java.awt.image.BufferedImage;
import java.awt.image.DataBufferInt;
import java.io.BufferedOutputStream;
import java.util.Map;

public final class Film {
    static final Map<String,String> captions = Map.of(
        "valley","風と光が渡る谷", "lava","溶岩流と冷え固まる岩肌", "sky","夕暮れの雲海", "glass","ガラスの屈折と反射",
        "meadow","風になびく草原", "sparks","舞い上がる火の粉");
    static final Map<String,String> category = Map.of(
        "valley","ENVIRONMENT", "lava","FLUID", "sky","ATMOSPHERE", "glass","SURFACE",
        "meadow","NATURE", "sparks","PARTICLES");

    static final String[] styles={"フォトリアル風","映画風","アニメ風","スタイライズ風","ローポリ風","ドット絵風"};

    static int[] caption(String key,int width,int height,int style) {
        String title=style < 0 ? captions.get(key) : styles[style];
        String section=style < 0 ? category.get(key) : "STYLE 0"+(style+1);
        BufferedImage layer=new BufferedImage(width,height,BufferedImage.TYPE_INT_ARGB);
        Graphics2D g=layer.createGraphics();
        double scale=height/720.;
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING,RenderingHints.VALUE_ANTIALIAS_ON);
        g.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING,RenderingHints.VALUE_TEXT_ANTIALIAS_ON);
        g.scale(scale,scale);
        g.setPaint(new GradientPaint(0,507,new Color(0,0,0,0),0,720,new Color(1,4,9,166)));
        g.fillRect(0,507,1280,213);
        g.setColor(new Color(246,248,246,224));
        g.setFont(new Font("SansSerif",Font.BOLD,14));
        var label=new StringBuilder();
        for(int i=0;i<section.length();i++){
            if(i>0) label.append(' ');
            label.append(section.charAt(i));
        }
        g.drawString(label.toString(),62,615);
        g.setColor(Color.WHITE);
        g.setFont(new Font("SansSerif",Font.BOLD,32));
        if (g.getFont().canDisplayUpTo(title)>=0) throw new IllegalStateException("Japanese font unavailable");
        g.drawString(title,60,661);
        g.dispose();
        return ((DataBufferInt)layer.getRaster().getDataBuffer()).getData();
    }

    public static void main(String[] args) throws Exception {
        String key=args[0];
        Path dir=Path.of(args[1]);
        int width=Integer.parseInt(args[2]), height=width*9/16, fps=Integer.parseInt(args[3]);
        int count=Integer.parseInt(args[4]);
        boolean weather="1".equals(System.getenv("WEATHER")) || key.equals("valley");
        boolean fast="1".equals(System.getenv("FAST"));
        int style=Integer.parseInt(System.getenv().getOrDefault("STYLE","0"));
        if(style<0 || style>5) throw new IllegalArgumentException("STYLE must be 0..5");
        if(!weather && (style!=0 || fast)) throw new IllegalArgumentException("FAST/STYLE require WEATHER=1");
        boolean reel="1".equals(System.getenv("STYLE_REEL"));
        if(reel && !weather) throw new IllegalArgumentException("STYLE_REEL requires WEATHER=1");
        int[] label="0".equals(System.getenv("CAPTIONS")) ? new int[width*height] : caption(key,width,height,-1);
        byte[] rgb=new byte[width*height*3];
        int[] lut=new int[65536];
        for(int i=0;i<lut.length;i++){
            float x=Float.float16ToFloat((short)i);
            lut[i]=Float.isFinite(x) ? Math.round(Math.clamp(x,0f,1f)*255f) : -1;
        }
        int stride=(width*8+255)&~255, size=stride*height;
        ByteBuffer data=ByteBuffer.allocateDirect(size).order(ByteOrder.LITTLE_ENDIAN);
        var gpu=DawnWebGpu.open("");
        var out=new BufferedOutputStream(System.out,1<<20);
        try(var grid=new ComputeGrid2D(gpu,width,height,fps,Files.readString(dir.resolve("step.wgsl")),
                Files.readString(dir.resolve("resolve.wgsl")),1,1,1)) {
            var read=gpu.createBuffer("film",size,BufferUsage.MAP_READ|BufferUsage.COPY_DST);
            try {
                for(int k=0;k<count;k++){
                    if(reel && k%(fps*2)==0) {
                        style=(k/(fps*2))%styles.length;
                        label=caption(key,width,height,style);
                    }
                    var enc=gpu.createCommandEncoder("field film");
                    double t=(double)k/fps;
                    if(weather) grid.encode(enc,t,Weather.at(t,fast,style));
                    else grid.encode(enc,t);
                    enc.copyTextureToBuffer(grid.output(),0,0,0,width,height,read,0,stride);
                    gpu.submit(enc.finish());
                    grid.afterSubmit();
                    gpu.readBuffer(read,0,size,data.clear());
                    if(gpu.errorCount()!=0) throw new IllegalStateException(gpu.lastError());
                    for(int y=0,idx=0;y<height;y++) for(int x=0;x<width;x++,idx++){
                        int offset=y*stride+x*8, overlay=label[idx], a=overlay>>>24;
                        for(int c=0;c<3;c++){
                            int v=lut[data.getShort(offset+2*c)&65535];
                            if(v<0) throw new ArithmeticException("Non-finite pixel at "+idx);
                            int ink=(overlay>>>(16-8*c))&255;
                            rgb[3*idx+c]=(byte)((ink*a+v*(255-a)+127)/255);
                        }
                    }
                    out.write(rgb);
                }
                out.flush();
            } finally {read.destroy();}
        } finally {gpu.destroy();}
    }
}
