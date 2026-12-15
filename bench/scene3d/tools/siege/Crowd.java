package siege;

import java.util.Arrays;
import java.util.Random;

/** Fixed 30 Hz, deterministic local steering. All agents persist across camera cuts. */
public final class Crowd {
    static final int SIDE=4096, N=2*SIDE, W=128, H=128;
    static final double DT=1.0/30;
    final double[] x=new double[N], z=new double[N], y=new double[N], vx=new double[N], vz=new double[N],
        vy=new double[N], turn=new double[N], spin=new double[N], lane=new double[N],
        speed=new double[N], steerX=new double[N], steerZ=new double[N], angle=new double[N];
    final int[] next=new int[N], heads=new int[W*H], wait=new int[N], stagger=new int[N],
        target=new int[N], effort=new int[N], order=new int[N], counts=new int[48];
    final double[] ox=new double[9], oz=new double[9];
    final Random rng=new Random(731);
    int frame, clashes, throwsCount, spells, crush, air, hits;
    public Crowd() {
        Arrays.fill(target,-1);
        for(int i=0;i<N;i++){
            int k=i%SIDE, row=k/128;
            double s=k%2==0?-1:1;
            lane[i]=s*(6.4+(k/2%64)*1.37+(k/32%4)*1.42);
            x[i]=lane[i]+rng.nextDouble()*.46;
            z[i]=(i<SIDE?-49-row*1.79:row<10?-28+row*1.86:7+(row-10)*1.86)+rng.nextDouble()*.78;
            speed[i]=3.3+1.53*rng.nextDouble();
            angle[i]=i<SIDE?0:Math.PI;
            vz[i]=i<SIDE?3.9:row<10?-3.6:0;
        }
    }
    static int cell(double x,double z){
        int cx=Math.clamp((int)(x*.5+64),1,W-2), cz=Math.clamp((int)(z*.5+75),1,H-2);
        return cx+cz*W;
    }
    void launch(int i,double dx,double dz,double push,double up){
        if(y[i]>.12 || stagger[i]>0)return;
        vx[i]=dx*push; vz[i]=dz*push; vy[i]=up; y[i]=.04;
        spin[i]=rng.nextBoolean()?1:-1;
        stagger[i]=26+(int)(up*3.3); wait[i]=stagger[i]+7; throwsCount++;
    }
    // Shared by the VFX timeline and the force field.
    public static double center(int wave){
        return switch(wave) {
            case 0 -> -38; case 1 -> -36; case 2 -> -33; case 3 -> -29;
            case 4 -> -23; case 5 -> -19; case 6 -> -10; case 7 -> 5;
            case 8 -> 9; case 9 -> -18; case 10 -> -14; case 11 -> 11;
            case 12 -> 15; case 13 -> 17; case 14 -> -13; case 15 -> 18;
            case 16 -> 21; case 17 -> 23; case 18 -> 26; default -> 27;
        };
    }
    public static double impactX(int wave,int j){
        double step = center(wave)>0 ? 2.7 : 5.6;
        return (j-11.5)*step+Math.sin(j*53.1+wave)*1.4;
    }
    public static double impactZ(int wave,int j){
        return center(wave)+Math.cos(j*12.91+wave*3.7)*5.8;
    }
    public static double giantX(int j,double t){
        if(j==0)return t<31?0:5.2*Math.sin((t-31)*.22);
        return (j%2==0?1:-1)*(23+22*((j-1)/2))+4*Math.sin(.42*t+j);
    }
    public static double giantZ(int j,double t){
        if(j==0)return t<26?-54+1.87*t:-5.38+Math.min(37,Math.max(0,t-28.4)*.79);
        return Math.min(-9,-43+t*1.4)+Math.sin(j+t*.33)*5;
    }
    void burst(double px,double pz,double radius,double power){
        for(int i=0;i<N;i++){
            double dx=x[i]-px,dz=z[i]-pz,rr=dx*dx+dz*dz;
            if(rr>=radius*radius || stagger[i]>0 || y[i]>.1)continue;
            double d=Math.sqrt(rr+.0001);
            launch(i,dx/d,dz/d,4+power*(1-d/radius),power*(1.13-.49*d/radius));
            spells++;
        }
    }
    void choose(int i,double t){
        // Local pursuit and separation. Refresh one third of the targets per tick.
        int nearest=-1;
        double best=15.99;
        int h=cell(x[i],z[i]);
        for(int dz=-W;dz<=W;dz+=W)for(int dx=-1;dx<=1;dx++)
            for(int j=heads[h+dz+dx];j!=-1;j=next[j]){
                if((i<SIDE)==(j<SIDE) || stagger[j]>0) continue;
                double u=x[j]-x[i],w=z[j]-z[i],r=u*u+w*w;
                if(r<best){nearest=j;best=r;}
            }
        target[i]=nearest;
        double tx,tz;
        boolean vanguard=i<SIDE && Math.abs(lane[i])<36 && t>12 && z[i]<9;
        if(nearest>=0 && !vanguard){
            tx=x[nearest]-x[i];tz=z[nearest]-z[i];
        }else if(i<SIDE){
            if(t<24 && !vanguard){tx=lane[i]-x[i];tz=-4-z[i];}
            else if(z[i]<3.2){
                // Center ranks flood the breach. The wings continue fighting outside.
                double flank=vanguard?.14:.86;
                tx=lane[i]*flank-x[i];tz=(flank<.5?11:-8)-z[i];
                if(Math.abs(x[i])>7.1 && z[i]>-6.5)tz=-5.6-z[i];
            }else{tx=lane[i]*.84-x[i];tz=49-z[i];}
        }else if(z[i]<0){
            tx=lane[i]-x[i];tz=-52-z[i];
        }else{
            tx=(t<27?lane[i]:lane[i]*.44)-x[i];tz=(t<27?5+(i%SIDE/128-10)*1.15:14+Math.abs(lane[i])*.23)-z[i];
        }
        double s=speed[i]/Math.sqrt(.35+tx*tx+tz*tz);
        steerX[i]=tx*s;steerZ[i]=tz*s;
    }
    void clampWall(int i,double t){
        // A little space around the two captains. Leave airborne bodies untouched.
        double a=x[i]+13,b=z[i]+34;
        if(y[i]<.1 && a*a+b*b<30.25){
            double d=5.5/Math.sqrt(a*a+b*b+1e-10);
            x[i]=-13+a*d;z[i]=-34+b*d;
        }
        if((t<26.72 || Math.abs(x[i])>7.5) && Math.abs(z[i])<2.64 && y[i]<10){
            z[i]=Math.copySign(2.64,z[i]);vz[i]=0;
        }
    }
    void tick(){
        double t=frame*DT;
        Arrays.fill(heads,-1);
        for(int i=0;i<N;i++){
            if(y[i]>.22)continue;
            int h=cell(x[i],z[i]);next[i]=heads[h];heads[h]=i;
        }
        if(frame>=138){
            int wave=(frame-138)/120, delta=(frame-138)%120;
            if(wave<20 && delta<24){
                int j=delta*13%24;
                burst(impactX(wave,j),impactZ(wave,j),wave%4==3?5:3.25,wave%4==3?11:8.8);
            }
        }
        if(frame==791)burst(0,0,12,13);
        for(int j=0;j<9;j++){ox[j]=giantX(j,t);oz[j]=giantZ(j,t);}
        air=0;
        for(int i=0;i<N;i++){
            if(wait[i]>0)wait[i]--;
            if(stagger[i]>0)stagger[i]--;
            if(y[i]>0){
                air++;vy[i]-=19.6*DT;y[i]+=vy[i]*DT;
                turn[i]+=spin[i]*6.55*DT;
                if(y[i]<=0){y[i]=0;vy[i]=0;turn[i]=spin[i]*1.545;vx[i]*=.22;vz[i]*=.22;}
            }else if(stagger[i]>0){
                turn[i]*=stagger[i]<9?.72:1;vx[i]*=.78;vz[i]*=.78;
            }else{
                if(frame==0 || (frame+i)%3==0)choose(i,t);
                turn[i]*=.56;
                int enemy=target[i];
                if(enemy>=0 && stagger[enemy]==0){
                    double dx=x[enemy]-x[i],dz=z[enemy]-z[i],r=dx*dx+dz*dz;
                    if(r<1.68 && wait[i]==0 && !(i<SIDE && t>12 && Math.abs(lane[i])<36 && z[i]<6)){
                        hits++;wait[i]=22+rng.nextInt(23);effort[i]=14;
                        double strength= Math.hypot(vx[i]-vx[enemy],vz[i]-vz[enemy]);
                        double inv=1/Math.sqrt(.001+r);
                        if(strength>6.25 || rng.nextDouble()<.039){
                            launch(enemy,dx*inv,dz*inv,3.6+.38*strength,5+.55*strength);
                            clashes++;
                        }else{
                            vx[enemy]+=dx*inv*4.8;vz[enemy]+=dz*inv*4.8;
                            wait[enemy]=Math.max(5,wait[enemy]);
                        }
                        vx[i]*=.29;vz[i]*=.29;
                    }
                }
                double accel=wait[i]>16?.18:1;
                if(enemy>=0 && stagger[enemy]==0 && Math.hypot(x[enemy]-x[i],z[enemy]-z[i])<1.21)accel=-.1;
                vx[i]+=.21*(accel*steerX[i]-vx[i]);vz[i]+=.21*(accel*steerZ[i]-vz[i]);
                if(frame%3==i%3 && Math.abs(steerX[i])+Math.abs(steerZ[i])>.36)
                    {double diff=Math.atan2(steerX[i],steerZ[i])-angle[i];angle[i]+=.58*Math.atan2(Math.sin(diff),Math.cos(diff));}
                if(effort[i]>0){turn[i]=.34*Math.sin(effort[i]--*.224);}
                for(int j=0;j<9;j++){
                    double dx=x[i]-ox[j];
                    if(Math.abs(dx)>4)continue;
                    double dz=z[i]-oz[j],rr=dx*dx+dz*dz;
                    if(rr<(j==0?12:5)){
                        double inv=1/Math.sqrt(rr+.001);
                        launch(i,dx*inv,dz*inv,9,9.4);crush++;break;
                    }
                }
            }
            x[i]+=vx[i]*DT;z[i]+=vz[i]*DT;
            clampWall(i,t);
        }
        // Equal-mass horizontal contact solver; test each pair just once.
        for(int i=0;i<N;i++){
            if(y[i]>.22)continue;
            int h=cell(x[i],z[i]);
            for(int dz=-W;dz<=W;dz+=W)for(int dx=-1;dx<=1;dx++)
                for(int j=heads[h+dx+dz];j!=-1;j=next[j]){
                    if(j>=i || y[j]>.22)continue;
                    double a=x[i]-x[j],b=z[i]-z[j],r=a*a+b*b;
                    if(r>.81 || r<1e-10)continue;
                    double d=Math.sqrt(r), push=.5*(.9-d)/d;
                    x[i]+=a*push;x[j]-=a*push;z[i]+=b*push;z[j]-=b*push;
                    double approach=Math.min(0,(vx[i]-vx[j])*a+(vz[i]-vz[j])*b);
                    double impulse=.54*approach/r;
                    vx[i]-=impulse*a;vx[j]+=impulse*a;vz[i]-=impulse*b;vz[j]+=impulse*b;
                }
        }
        for(int i=0;i<N;i++)clampWall(i,t);
        frame++;
    }
    public void advance(int index){
        if(index<frame-1)throw new IllegalArgumentException("clock moved backwards");
        while(frame<=index)tick();
    }
    public int airborne(){return air;}
    public int melee(){return hits;}
    public int thrown(){return throwsCount;}
    public int blast(){return spells;}
    public int trampled(){return crush;}
    public int charged(){return clashes;}
    // Buckets by faction and distance. Preserve full population and stable pose phases.
    public double[] pose(double cx,double cy,double cz,double fx,double fy,double fz){
        Arrays.fill(counts,0);
        for(int i=0;i<N;i++){
            double dx=x[i]-cx, dz=z[i]-cz, dy=y[i]-cy, d=dx*dx+dy*dy+dz*dz;
            // Conservative diagonal FOV, with padding for offscreen shadow casters.
            double depth=dx*fx+dy*fy+dz*fz+8;
            if(depth<0 || depth*depth<.39*d){order[i]=-1; continue;}
            int b=((i<SIDE?0:3)+(d<12*12?0:d<29*29?1:2))*8+(i&7);
            order[i]=b;counts[b]++;
        }
        int[] cursor=new int[48];
        int visible=0;for(int n:counts)visible+=n;
        double[] result=new double[48+(visible+96)*6];
        int p=48;
        for(int j=0;j<48;j++){result[j]=counts[j];cursor[j]=p;p+=counts[j]*6;}
        for(int i=0;i<N;i++){
            int b=order[i];if(b<0)continue;
            int at=cursor[b];cursor[b]+=6;
            result[at]=x[i];result[at+1]=y[i];result[at+2]=z[i];result[at+3]=angle[i];
            result[at+4]=turn[i];result[at+5]=i;
            if(effort[i]>0 && stagger[i]==0)result[at+5]+=N*effort[i];
        }
        for(int j=0;j<96;j++){
            int i=j*85+42;
            result[p]=x[i];result[p+1]=y[i];result[p+2]=z[i];result[p+3]=angle[i];
            result[p+4]=turn[i];result[p+5]=i;p+=6;
        }
        return result;
    }
}
