import java.awt.*;
import java.awt.image.BufferedImage;
import java.io.File;
import java.util.Random;
import javax.imageio.ImageIO;

// Eight blades above eight fascia strips. Keep glyphs at full resolution until mip generation.
class Type extends Surfaces {
    // Shared patina at metre scale. Use independent base colour and PBR data textures.
    static void patina() throws Exception {
        int n=1024;
        var tint=new BufferedImage(n,n,BufferedImage.TYPE_INT_RGB);
        var metalRough=new BufferedImage(n,n,BufferedImage.TYPE_INT_RGB);
        for(int j=0;j<n;j++) for(int i=0;i<n;i++) {
            double u=i/(double)n,v=j/(double)n;
            double stain=noise(u,v,5,4)+.52*noise(u,v,19,21)+.26*noise(u,v,47,55);
            double grain=noise(u,v,241,267)+.75*(rand(i,j)-.5);
            double brush=noise(u,v,33,423);
            double scratch=brush>.35 && grain>.02 ? .58 : 0;
            double oxide=Math.max(0,stain+.26*grain-.16);
            double value=241-97*oxide+19*grain+21*brush+scratch*45;
            tint.setRGB(i,j,clamp(value+28*oxide)<<16|clamp(value)<<8|clamp(value-43*oxide));
            int rough=clamp(161+123*stain+55*grain+45*brush+67*scratch);
            int metal=clamp(249-165*oxide-24*scratch);
            metalRough.setRGB(i,j,(255<<16)|(rough<<8)|metal);
        }
        ImageIO.write(tint,"png",new File("assets/noon-wear.png"));
        ImageIO.write(metalRough,"png",new File("assets/noon-mr.png"));
    }

    static void line(Graphics2D g,String s,int w,int y,int h,int color,String face) {
        g.setFont(new Font(face,Font.BOLD,h));
        var m=g.getFontMetrics();
        var t=g.getTransform();
        g.translate(w*.05,y+(h+m.getAscent()-m.getDescent())*.5);
        g.scale(.90*w/m.stringWidth(s),1);
        g.setColor(new Color(color));
        g.drawString(s,0,0);
        g.setTransform(t);
    }
    public static void main(String[] args)throws Exception {
        patina();
        String[] titles={"中華そば","朝日荘","やきとり","茶","理髪","修理","ゆ","松の湯",
                         "八 百 春","中 華 飯 店　来 々 軒","酒 ・ 食 料 品","中 華 そ ば　餃 子",
                         "本日の定食　六五〇円","やきとり　夕方五時より","青 果 卸　八 百 春","冷し中華　始めました"};
        String[] small={"自家製麺","空 室 有","炭 火","川 村 園","紳士・子供","時計・眼鏡","銭 湯","入浴料",
                         "新鮮な野菜とくだもの　　毎朝市場から直送","電話  03（381）2518","酒　　たばこ　　日用雑貨","毎度ありがとうございます",
                         "ごはん大盛り無料","炭火焼　松","地場野菜　季節の果物","自家製のたまご麺"};
        int[] bg={0x891709,0x113e31,0x23160e,0x092621,0xf7eedb,0x12352e,0x203743,0x9f150c,
                  0xffefbe,0xf5bf5c,0x300c0d,0xfaca62,0x591708,0x271711,0x184639,0x821818};
        int[] ink={0xffedae,0xf1e7a2,0xffb24b,0xffffcd,0x282227,0xffe450,0xfcfff6,0xfbf5df,
                   0x254127,0x68130e,0xffbd79,0x641519,0xffedb9,0xe66147,0xffefd5,0xfcebbf};
        var im=new BufferedImage(2048,2048,BufferedImage.TYPE_INT_RGB);
        var g=im.createGraphics();
        var rng=new Random(92);
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING,RenderingHints.VALUE_ANTIALIAS_ON);
        for(int i=0;i<16;i++) {
            boolean blade=i<8;
            int x = blade?i*256:i%2*1024, y = blade?0:1024+(i-8)/2*256;
            int w=blade?256:1024,h=blade?1024:256;
            g.translate(x,y);
            g.setClip(0,0,w,h);
            g.setColor(new Color(bg[i]));
            g.fillRect(0,0,w,h);
            if(i==4) {
                for(int k=-1;k<12;k++) {
                    g.setColor(new Color(k%2==0?0xc81415:0x0d5085));
                    g.fillPolygon(new int[]{0,w,w,0},new int[]{k*102,k*102-115,k*102-58,k*102+57},4);
                }
            } else if(blade) {
                String s=titles[i];
                if(s.length()==1) {
                    g.setColor(new Color(0x42fbb8));
                    g.setStroke(new BasicStroke(10));
                    // This sign is 437 x 820 mm, unlike the other tall blades.
                    g.drawOval(21,255,214,458);
                    line(g,s,w,296,335,ink[i],"Serif");
                    line(g,small[i],w,757,111,ink[i],"Serif");
                } else {
                    int step=820/s.length();
                    for(int j=0;j<s.length();j++)
                        line(g,s.substring(j,j+1),w,45+step*j,step-10,ink[i],i==1?"SansSerif":"Serif");
                    g.setColor(new Color(ink[i]));
                    g.fillRect(14,880,228,120);
                    line(g,small[i],w,898,76,bg[i],"SansSerif");
                }
            } else {
                line(g,titles[i],w,9,168,ink[i],i%2==0?"SansSerif":"Serif");
                line(g,small[i],w,185,48,ink[i],"SansSerif");
            }
            g.setColor(new Color(ink[i]));
            g.setStroke(new BasicStroke(4));
            g.drawRect(10,10,w-20,h-20);
            for(int b=0;b<18000;b++) {
                g.setColor(new Color(31,19,7,rng.nextInt(53)));
                g.fillRect(rng.nextInt(w),rng.nextInt(h),1+rng.nextInt(3),1+rng.nextInt(5));
            }
            g.translate(-x,-y);
        }
        g.dispose();
        ImageIO.write(im,"png",new File("assets/noon-type.png"));
    }
}
