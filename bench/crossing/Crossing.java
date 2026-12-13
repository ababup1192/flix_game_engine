import java.awt.*;
import java.awt.image.BufferedImage;
import javax.imageio.ImageIO;
import java.io.File;
import static java.lang.Math.*;

// Wet asphalt. Paint and road furniture are modeled separately.
class Crossing extends Surfaces {
    static void road()throws Exception {
        int n=1024;
        BufferedImage img=new BufferedImage(n,n,BufferedImage.TYPE_INT_ARGB);
        for(int y=0;y<n;y++)for(int x=0;x<n;x++){
            double u=x/(double)n,v=y/(double)n;
            double base=noise(u,v,6,8)+.45*noise(u,v,28,36);
            double grit=rand(x,y)-.5, ripple=noise(u,v,123,539);
            double shade=42+17*base+26*grit+16*ripple;
            int alpha=clamp(185+94*base+42*grit+74*ripple);
            img.setRGB(x,y,(alpha<<24)|(clamp(shade*.69)<<16)|(clamp(shade*.84)<<8)|clamp(shade*1.14));
        }
        ImageIO.write(img,"png",new File("assets/wet.png"));
    }
    // Separate from the photographic atlas so type stays crisp on long fascia boards.
    static void fascia() throws Exception {
        String[] names={"S H I B U Y A   T S U T A Y A","Q F R O N T","STARBUCKS   COFFEE","西 武  渋 谷 店",
            "渋谷駅  Shibuya Station","渋谷駅前","渋 谷 セ ン タ ー 街","大 盛 堂 書 店",
            "SHIBUYA  109","渋谷駅前ビル","銀  行","渋谷スクランブル交差点"};
        int[] base={0x192026,0x414852,0x142720,0xe9e8e3,0x16382f,0x14428a,0x283645,0xf1ece1,0x45353f,0x37404d,0x324373,0x225895};
        var out=new BufferedImage(1024,128*names.length,BufferedImage.TYPE_INT_RGB);
        var g=out.createGraphics();
        g.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING,RenderingHints.VALUE_TEXT_ANTIALIAS_ON);
        for(int i=0;i<names.length;i++){
            int y=128*i;
            g.setColor(new Color(base[i]));
            g.fillRect(0,y,1024,128);
            g.setFont(new Font("SansSerif",Font.BOLD,89));
            var m=g.getFontMetrics();
            double width=960.0/m.stringWidth(names[i]);
            var old=g.getTransform();
            g.translate(32,y+64+(m.getAscent()-m.getDescent())/2);
            g.scale(width,1);
            g.setColor(i==3||i==7?new Color(0x182341):new Color(0xf9f8ee));
            g.drawString(names[i],0,0);
            g.setTransform(old);
        }
        g.dispose();
        ImageIO.write(out,"png",new File("assets/fascia.png"));
    }
    static void shops() throws Exception {
        String[] labels={"中華そば","さくら湯","居酒屋","喫茶  森","理 髪 店","青 果 店","串 焼 き","大 衆 食 堂",
                        "御食事処　まつば","生鮮市場　八百勝","たばこ　切手・印紙","定食　もりそば　天ぷら",
                        "生ビール　五百円","本日の日替り定食","中華そば　六五〇円","営 業 中"};
        int[] paper={0x942215,0x1f4647,0xe8d4ae,0x1c372c,0x1b3544,0xc2b58c,0x361d17,0x662117,
                     0xd4bb81,0xe0dcc2,0x96221d,0x1a293a,0xb03521,0xe7deb9,0xefe0c8,0x233026};
        var img=new BufferedImage(2048,2048,BufferedImage.TYPE_INT_RGB);
        var g=img.createGraphics();
        g.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING,RenderingHints.VALUE_TEXT_ANTIALIAS_ON);
        for(int i=0;i<labels.length;i++){
            var orig=g.getTransform();
            boolean vertical=i<8;
            int w=vertical?256:1024,h=vertical?1024:256;
            g.translate(vertical?i*256:(i%2)*1024,vertical?0:1024+(i-8)/2*256);
            g.setColor(new Color(paper[i]));
            g.fillRect(0,0,w,h);
            g.setColor(new Color((paper[i]>>16)>178?0x29231f:0xffefd0));
            g.setStroke(new BasicStroke(5));
            g.drawRect(13,13,w-26,h-26);
            String word=vertical?labels[i].replace(" ",""):labels[i];
            g.setFont(new Font(i%3==0?"Serif":"SansSerif",Font.BOLD,vertical?194:106));
            var m=g.getFontMetrics();
            if(vertical){
                for(int j=0;j<word.length();j++){
                    String letter=word.substring(j,j+1);
                    g.drawString(letter,(w-m.stringWidth(letter))/2,120+(int)(792*(j+.5)/word.length())+66);
                }
            }else{
                g.translate(53,0); g.scale(918.0/m.stringWidth(word),1.42);
                g.drawString(word,0,126);
            }
            g.setTransform(orig);
        }
        g.dispose();
        ImageIO.write(img,"png",new File("assets/shops.png"));
    }
    // Transmittance profile for dust in the shafts above the street.
    static void mist() throws Exception {
        int n=512;
        var tex=new BufferedImage(n,n,BufferedImage.TYPE_INT_ARGB);
        for(int j=0;j<n;j++)for(int i=0;i<n;i++){
            double x=(double)i/n, y=(double)j/n;
            double phase=sin(PI*y)*pow(sin(PI*x),1.8);
            double mottling=1+noise(x,y,61,4)*.33+noise(x,y,5,9)*.58;
            int alpha=clamp(41*phase*mottling);
            tex.setRGB(i,j,(alpha<<24)|0xfff0cb);
        }
        ImageIO.write(tex,"png",new File("assets/mist.png"));
    }
    public static void main(String[] args)throws Exception{
        road();fascia();shops();mist();surface("stone");surface("alloy");
    }
}
