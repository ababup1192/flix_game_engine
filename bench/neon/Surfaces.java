import java.awt.*;
import java.awt.image.BufferedImage;
import java.io.File;
import javax.imageio.ImageIO;
import static java.lang.Math.*;

// Original type, enamel borders and brushed asphalt for all three players.
class Surfaces {
    static String[] words = {"電脳街","夜光飯店","星屑劇場","青空薬局","極楽湯","雷神電機","月面酒場","深夜喫茶",
        "二十四時","銀河市場","不夜城","音響研究","霧雨駅","東都銀行","映画館","北極星",
        "霧雨横丁   KIRISAME","麺処  あかり","終夜営業   24H","東雲線   SHINONOME",
        "星野電機  HOSHINO","食堂  ツバメ","喫茶   ORBIT","青葉書店  BOOKS"};
    static int[] colors = {0x28edff,0xff3a53,0xffba60,0x30ffad,0xff5133,0x7eefff,0xff5197,0x9494ff};
    static void signs() throws Exception {
        BufferedImage out=new BufferedImage(2048,3072,BufferedImage.TYPE_INT_RGB);
        Graphics2D g=out.createGraphics();
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING,RenderingHints.VALUE_ANTIALIAS_ON);
        for(int i=0;i<words.length;i++) {
            boolean v=i<16;
            int x=v?i%8*256:i%2*1024, y=v?i/8*1024:2048+(i-16)/2*256;
            int w=v?256:1024,h=v?1024:256;
            g.translate(x,y);
            Color accent=new Color(colors[i%8]);
            boolean solid=i%4==2;
            g.setColor(solid?accent:new Color(0x07101b));g.fillRect(0,0,w,h);
            g.setColor(solid?new Color(0x241321):accent);
            g.setStroke(new BasicStroke(8)); g.drawRoundRect(16,16,w-32,h-32,28,28);
            g.setStroke(new BasicStroke(2)); g.drawRoundRect(27,27,w-54,h-54,20,20);
            String s=words[i];
            if(v) {
                g.setFont(new Font("Hiragino Sans",Font.BOLD,184));
                for(int j=0;j<s.length();j++)
                    g.drawString(s.substring(j,j+1),36,96+760*(2*j+1)/(s.length()*2)+66);
                g.setFont(new Font("Monospaced",Font.BOLD,40)); g.drawString("K / "+(i+10),55,947);
                g.fillRoundRect(72,60,112,10,6,6);
            } else {
                int size=154;
                do {g.setFont(new Font("Hiragino Sans",Font.BOLD,size--));}while(g.getFontMetrics().stringWidth(s)>906);
                g.drawString(s,(w-g.getFontMetrics().stringWidth(s))/2,128+size*3/8);
            }
            g.setColor(new Color(0,0,0,32));for(int l=1;l<h;l+=5)g.drawLine(0,l,w,l);
            g.translate(-x,-y);
        }
        g.dispose();ImageIO.write(out,"png",new File("assets/atlas.png"));
    }
    static double rand(int x,int y) {
        int h=x*334214467+y*146059723;
        h=(h^(h>>>15))*1597334677;
        return ((h^(h>>>16))&65535)/65535.0;
    }
    static double noise(double x,double y,int a,int b) {
        x*=a;y*=b;
        int i=(int)x,j=(int)y,k=(i+1)%a,l=(j+1)%b;
        double u=x-i,v=y-j;
        return (rand(i,j)*(1-u)+rand(k,j)*u)*(1-v)+(rand(i,l)*(1-u)+rand(k,l)*u)*v-.5;
    }
    static int clamp(double x){return (int)max(0,min(x,255));}
    static void asphalt() throws Exception {
        int n=1536;
        BufferedImage out=new BufferedImage(n,n,BufferedImage.TYPE_INT_ARGB);
        for(int j=0;j<n;j++) for(int i=0;i<n;i++) {
            double u=i/(double)n,v=j/(double)n;
            double grit=noise(u,v,512,448)+rand(i,j)-.5;
            double body=noise(u,v,6,9)+.55*noise(u,v,16,24)+.26*noise(u,v,45,80);
            double ripple=noise(u,v,84,450)+.46*noise(u,v,160,780);
            double wet=body+.32*ripple+.20*grit;
            double alpha=169+127*wet+80*ripple+44*grit;
            double value=30+12*body+21*grit+16*ripple;
            if((abs(u-.094)<.007||abs(u-.906)<.007||abs(u-.5)<.006&&v<.31)&&wet+grit>-.7){
                value=116+48*grit; alpha+=44;
            }
            int c=clamp(value);
            out.setRGB(i,j,(max(40,clamp(alpha))<<24)|(clamp(value*.67)<<16)|(c<<8)|clamp(value*1.25));
        }
        ImageIO.write(out,"png",new File("assets/wet.png"));
    }
    static void surface(String kind)throws Exception {
        int n=768;
        BufferedImage img=new BufferedImage(n,n,BufferedImage.TYPE_INT_RGB);
        for(int j=0;j<n;j++)for(int i=0;i<n;i++){
            double u=i/(double)n,v=j/(double)n;
            double coarse=noise(u,v,5,4), fine=noise(u,v,190,130), dust=rand(i,j)-.5;
            double z=216+56*coarse+44*fine+36*dust+38*noise(u,v,60,11);
            if(kind.equals("timber")){
                double f=u+0.008*sin(v*12.566+u*25.13)+.006*noise(u,v,24,6);
                z=194+23*sin(f*120*PI)+55*noise(u,v,176,7)+39*noise(u,v,41,3)+27*dust;
                if(i%128<3)z*=.51;
            }else if(kind.equals("alloy")){
                z=217+46*noise(u,v,5,620)+16*dust+22*coarse;
                if(i%384<3 || j%256<3)z*=.44;
                if(hypot(abs(i%384-192)-176,abs(j%256-128)-112)<5)z*=.42;
            }else{
                if(i%384<4||j%192<3)z*=.57;
                if(fine+dust>.75)z*=.42;
            }
            img.setRGB(i,j,clamp(z)*0x010101);
        }
        ImageIO.write(img,"png",new File("assets/"+kind+".png"));
    }
    public static void main(String[] args)throws Exception{signs();asphalt();surface("timber");surface("alloy");surface("stone");}
}
