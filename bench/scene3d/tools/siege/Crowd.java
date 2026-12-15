package siege;

import java.util.Arrays;
import java.util.Random;

/** Fixed 30 Hz, deterministic local steering. All agents persist across camera cuts. */
public final class Crowd {
    // Force the scene dependency before sampling the assembly time.
    public static long afterScene(int groups){
        if(groups<1) throw new IllegalStateException("empty scene");
        return System.nanoTime();
    }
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
    final int[] rival=new int[N], contact=new int[N], style=new int[N], combo=new int[N], last=new int[N];
    final boolean[] lead=new boolean[N];
    final double[] steps=new double[N], prevX=new double[N],prevZ=new double[N],
        sparkX=new double[N],sparkZ=new double[N],sparkY=new double[N];
    int active, peak, pairs;
    void release(int i){
        int j=rival[i];
        if(j<0)return;
        rival[i]=rival[j]=-1;
        wait[i]=wait[j]=9;
        target[i]=target[j]=-1;
    }
    void index(){
        Arrays.fill(heads,-1);
        for(int i=0;i<N;i++){
            if(y[i]>.22)continue;
            int h=cell(x[i],z[i]);next[i]=heads[h];heads[h]=i;
        }
    }
    double height(int i){
        int a=i<SIDE?i:rival[i];
        return (style[i]==1?1.11:style[i]==2?1.63:1.38)-(a%2==0?.14:0);
    }
    boolean advancing(int i,double t){
        return i<SIDE && t>12 && Math.abs(lane[i])<43 && z[i]<24;
    }
    void exchange(double t){
        // Settle both sides together before any agent updates its velocity.

        for(int i=0;i<SIDE;i++){
            int j=rival[i];
            if(j<0){
                j=target[i];
                if(j<0 || rival[j]>=0 || wait[i]>0 || wait[j]>0 || stagger[i]>0 || stagger[j]>0)continue;
                if(advancing(i,t))continue;
                if(Math.hypot(x[j]-x[i],z[j]-z[i])>2.19)continue;
                rival[i]=j;rival[j]=i;pairs++;
                contact[i]=contact[j]=frame+10+rng.nextInt(9);
                style[i]=style[j]=rng.nextInt(3);
                lead[i]=rng.nextBoolean();lead[j]=!lead[i];
                combo[i]=3+rng.nextInt(5);
            }
            double dx=x[j]-x[i],dz=z[j]-z[i],d=Math.hypot(dx,dz);
            if(d>2.76 || advancing(i,t)){release(i);continue;}
            int age=frame-contact[i];
            if(age==0){
                hits++;last[i]=frame;
                sparkX[i]=(x[i]+x[j])*.5;sparkZ[i]=(z[i]+z[j])*.5;sparkY[i]=height(i);
                combo[i]--;
            }
            if(age==3){
                int b=lead[i]?j:i;
                double sign=(lead[i]?1:-1)/Math.max(d,.01);
                if(combo[i]==0){
                    launch(b,dx*sign,dz*sign,4.8,6.4);clashes++;continue;
                }
                vx[b]+=dx*sign*3.8;vz[b]+=dz*sign*3.8;
            }
            if(age==12){
                lead[i]=!lead[i];lead[j]=!lead[j];
                contact[i]=contact[j]=frame+12+rng.nextInt(12);
                style[i]=style[j]=(style[i]+1+rng.nextInt(2))%3;
            }

        }

    }
    void face(int i,int j){
        double dx=x[j]-x[i],dz=z[j]-z[i],d=Math.max(.01,Math.hypot(dx,dz));
        double drift=.42*Math.sin(frame*.074+(i<SIDE?i:j));
        double forward=Math.clamp((d-1.91)*4,-2.2,1.75);
        vx[i]+=.44*((dx*forward+dz*drift)/d-vx[i]);
        vz[i]+=.44*((dz*forward-dx*drift)/d-vz[i]);
        angle[i]=Math.atan2(dx,dz);
        int age=frame-contact[i];
        effort[i]=lead[i]?Math.max(0,8-Math.abs(age)):0;
        turn[i]=lead[i]?.028*effort[i]:-.25*Math.max(0,1-Math.abs(age-3)*.16);
    }
    public Crowd() {
        Arrays.fill(target,-1);Arrays.fill(rival,-1);Arrays.fill(last,-100);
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
        release(i);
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
        boolean vanguard=advancing(i,t);
        if(vanguard)target[i]=-1;
        if(i>=SIDE && t>=26.72 && z[i]>0 && z[i]<17 && Math.abs(x[i])<12){
            target[i]=-1;tx=lane[i]*.67-x[i];tz=22-z[i];
        }else if(nearest>=0 && !vanguard){
            tx=x[nearest]-x[i];tz=z[nearest]-z[i];
        }else if(i<SIDE){
            if(t<24 && !vanguard){tx=lane[i]-x[i];tz=-4-z[i];}
            else if(z[i]<3.2){
                // Center ranks flood the breach. The wings continue fighting outside.
                double flank=vanguard?.135:.86;
                tx=lane[i]*flank-x[i];tz=(flank<.5?11:-8)-z[i];
                if(Math.abs(x[i])>7.1 && z[i]>-6.5)tz=-5.6-z[i];
            }else{tx=lane[i]*.84-x[i];tz=49-z[i];}
        }else if(z[i]<0){
            tx=lane[i]-x[i];tz=-52-z[i];
        }else{
            tx=(t<27?lane[i]:lane[i]*.44)-x[i];tz=(t<27?5+(i%SIDE/128-10)*1.15:14+Math.abs(lane[i])*.23)-z[i];
        }
        double s=(vanguard?1.32:1)*speed[i]/Math.sqrt(.35+tx*tx+tz*tz);
        steerX[i]=tx*s;steerZ[i]=tz*s;
    }
    void clampWall(int i,double t){
        if((t<26.72 || Math.abs(x[i])>7.5) && Math.abs(z[i])<2.64 && y[i]<10){
            z[i]=Math.copySign(2.64,z[i]);vz[i]=0;
        }
    }
    void tick(){
        double t=frame*DT;
        System.arraycopy(x,0,prevX,0,N);System.arraycopy(z,0,prevZ,0,N);
        index();
        if(frame>=138){
            int wave=(frame-138)/120, delta=(frame-138)%120;
            if(wave<20 && delta<24){
                int j=delta*13%24;
                burst(impactX(wave,j),impactZ(wave,j),wave%4==3?5:3.25,wave%4==3?11:8.8);
            }
        }
        if(frame==791)burst(0,0,12,13);
        for(int j=0;j<9;j++){ox[j]=giantX(j,t);oz[j]=giantZ(j,t);}
        exchange(t);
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
                if(rival[i]>=0)face(i,rival[i]);
                else {
                    if(frame==0 || (frame+i)%3==0)choose(i,t);
                    turn[i]*=.56;
                    effort[i]=0;
                    int enemy=target[i];
                    double pace=1;
                    if(enemy>=0){
                        double d=Math.hypot(x[enemy]-x[i],z[enemy]-z[i]);
                        if(rival[enemy]>=0 && d<2.5)pace=-.12;
                        else if(d<2.18)pace=.08;
                    }
                    vx[i]+=.21*(pace*steerX[i]-vx[i]);vz[i]+=.21*(pace*steerZ[i]-vz[i]);
                    if(Math.abs(steerX[i])+Math.abs(steerZ[i])>.36){
                        double diff=Math.atan2(steerX[i],steerZ[i])-angle[i];
                        angle[i]+=.23*Math.atan2(Math.sin(diff),Math.cos(diff));
                    }
                }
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
        for(int pass=0;pass<2;pass++){
            index();
            // Equal-mass horizontal contact solver; test each pair just once.
            for(int i=0;i<N;i++){
                if(y[i]>.22)continue;
                int h=cell(x[i],z[i]);
                for(int dz=-W;dz<=W;dz+=W)for(int dx=-1;dx<=1;dx++)
                    for(int j=heads[h+dx+dz];j!=-1;j=next[j]){
                        if(j>=i || y[j]>.22)continue;
                        double a=x[i]-x[j],b=z[i]-z[j],r=a*a+b*b;
                        if(r>4.0 || r<1e-10)continue;
                        double gap=rival[i]==j?1.81:(rival[i]>=0 || rival[j]>=0?1.34:1.06);
                        if(r>=gap*gap)continue;
                        double d=Math.sqrt(r), push=.5*(gap-d)/d;
                        x[i]+=a*push;x[j]-=a*push;z[i]+=b*push;z[j]-=b*push;
                        double approach=Math.min(0,(vx[i]-vx[j])*a+(vz[i]-vz[j])*b);
                        double impulse=.54*approach/r;
                        vx[i]-=impulse*a;vx[j]+=impulse*a;vz[i]-=impulse*b;vz[j]+=impulse*b;
                    }
            }
            for(int i=0;i<N;i++)clampWall(i,t);
        }
        for(int i=0;i<N;i++){
            if(y[i]==0 && stagger[i]==0)steps[i]+=Math.hypot(x[i]-prevX[i],z[i]-prevZ[i]);
        }
        for(int i=0;i<N;i++)feet(i);
        active=0;
        for(int i=0;i<SIDE;i++)if(rival[i]>=0)active++;
        peak=Math.max(peak,active);
        frame++;
    }
    // Offline playback has no new inputs. Queue only the next step, after copying the
    // frame's render data and counters. join() propagates failure before any state read.
    private java.util.concurrent.CompletableFuture<Void> pending;
    private long stepNs;
    private void simulate(int index){
        long start=System.nanoTime();
        advance(index);
        stepNs=System.nanoTime()-start;
    }
    public long awaitFrame(int index){
        if(pending==null)simulate(index);
        else{
            pending.join();
            pending=null;
            if(frame!=index+1)throw new IllegalStateException("frame mismatch");
        }
        return stepNs;
    }
    public void prepareNext(int index){
        if(pending!=null || index!=frame)throw new IllegalStateException("not the next frame");
        pending=java.util.concurrent.CompletableFuture.runAsync(()->simulate(index));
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
    // The shot list only selects ordinary participants in the recorded seed.
    int subject(){
        return switch((frame-1)/90){
            case 1 -> 8; case 4 -> 197; case 5 -> 203; case 11 -> 308;
            case 14 -> 387; case 18 -> 1103; case 19 -> 2246;
            case 25 -> 1447; case 26 -> 314; default -> -1;
        };
    }
    public double[] focus(){
        int a=subject(),b=a<0?-1:rival[a];
        if(b<0)return new double[]{0,0,0,2,-1};
        return new double[]{(x[a]+x[b])*.5,(z[a]+z[b])*.5,Math.atan2(x[b]-x[a],z[b]-z[a]),(frame-1-contact[a])*DT,a};
    }
    public int engagements(){return active;}
    public int peakPairs(){return peak;}
    final double[] details=new double[4+16*N+5*SIDE];
    final int[] near=new int[3], bucket=new int[N];
    final double[] plantX=new double[N*2], plantZ=new double[N*2], lift=new double[N*2];
    void feet(int i){
        double a=angle[i],sn=Math.sin(a),cs=Math.cos(a);
        double walk=steps[i]/1.43+i*.37;
        for(int k=0;k<2;k++){
            int p=2*i+k;
            double w=k==0?.19:-.19;
            double phase=walk+.5*k;phase-=Math.floor(phase);
            double front=rival[i]<0?.0:w*1.28;
            double tx=x[i]+w*cs+front*sn,tz=z[i]-w*sn+front*cs;
            double dx=tx-plantX[p],dz=tz-plantZ[p];
            double dist=dx*dx+dz*dz;
            if(frame==0 || dist>.48 || y[i]>0){
                plantX[p]=tx;plantZ[p]=tz;lift[p]=0;
            }else if(phase<.5 || dist>.14){
                double pace=Math.min(.075,.11*(Math.abs(vx[i])+Math.abs(vz[i])));
                plantX[p]+=.46*dx+pace*sn;plantZ[p]+=.46*dz+pace*cs;
                lift[p]=Math.min(.128,2*pace)*Math.max(0,Math.sin(phase*6.283185));
            }else lift[p]*=.45;
        }
    }
    // Three contiguous species ranges, then one row per recent contact, never one per participant.
    public double[] detail(double cx,double cy,double cz){
        int[] offset={4,4+16*near[0],4+16*(near[0]+near[1])};
        int start=offset[2]+16*near[2];
        double[] data=details;
        for(int k=0;k<3;k++)data[k]=near[k];
        for(int i=0;i<N;i++){
            int kind=bucket[i];
            if(kind<0)continue;
            int p=offset[kind];offset[kind]+=16;
            int j=rival[i];
            data[p]=x[i];data[p+1]=z[i];data[p+2]=j<0?angle[i]:Math.atan2(x[j]-x[i],z[j]-z[i]);
            data[p+3]=j<0?2:(frame-1-contact[i])*DT;
            data[p+4]=lead[i]?1:0;
            data[p+5]=j<0?1:Math.hypot(x[i]-x[j],z[i]-z[j])*.5;
            data[p+6]=height(i);data[p+7]=style[i];data[p+8]=steps[i]*4.394+i*2.325;
            data[p+9]=Math.min(1,Math.hypot(vx[i],vz[i])*.29);
            for(int k=0;k<2;k++){
                data[p+10+k*3]=plantX[2*i+k];data[p+11+k*3]=lift[2*i+k];data[p+12+k*3]=plantZ[2*i+k];
            }
        }
        int p=start;
        for(int i=0;i<SIDE;i++){
            int age=frame-1-last[i];
            if(age>10)continue;
            double dx=sparkX[i]-cx,dz=sparkZ[i]-cz;
            double d=dx*dx+dz*dz+cy*cy;
            if(d>22500 || (d>625 && age>5) || (subject()>=0 && d<2.5))continue;
            data[p++]=sparkX[i];data[p++]=sparkY[i];data[p++]=sparkZ[i];data[p++]=age*DT;data[p++]=d;
        }
        data[3]=(p-start)/5;
        return Arrays.copyOf(data,p);
    }
    // Buckets by faction and distance. Preserve full population and stable pose phases.
    public double[] pose(double cx,double cy,double cz,double fx,double fy,double fz,
                         double ux,double uy,double uz,double tanY,double aspect){
        double tanX=tanY*aspect;
        double verticalPad=4*Math.sqrt(1+tanY*tanY),horizontalPad=4*Math.sqrt(1+tanX*tanX);
        double rx=uy*fz-uz*fy,ry=uz*fx-ux*fz,rz=ux*fy-uy*fx;
        Arrays.fill(counts,0);Arrays.fill(near,0);Arrays.fill(bucket,-1);
        int a=subject(),b=a<0?-1:rival[a];
        for(int i=0;i<N;i++){
            double dx=x[i]-cx, dz=z[i]-cz, dy=y[i]-cy, d=dx*dx+dy*dy+dz*dz;
            // Conservative diagonal FOV, with padding for offscreen shadow casters.
            double depth=dx*fx+dy*fy+dz*fz+8;
            if(depth<0 || depth*depth<.39*d){order[i]=-1; continue;}
            double along=depth-8;
            // Far LOD has no shadow pass. Keep a 4 m sphere for gear and tumbling.
            if(d>=29*29 && (Math.abs(dx*ux+dy*uy+dz*uz)>along*tanY+verticalPad ||
                Math.abs(dx*rx+dy*ry+dz*rz)>along*tanX+horizontalPad)){order[i]=-1;continue;}
            // Fade-out substitute for actors directly between the lens and the subject.
            if(b>=0 && i!=a && i!=b && along<2.32 && d-along*along<3.14){order[i]=-1;continue;}
            if(y[i]==0 && stagger[i]==0 && d<13*13 && along> -1.8 && (d<20 || along*along>.20*d)){
                int kind=i>=SIDE?0:(i%2==0?2:1);
                bucket[i]=kind;near[kind]++;order[i]=-1;continue;
            }
            int phase=(int)(steps[i]*5.59+i)&7;
            if(i<SIDE)phase=(phase&6)|(i&1);
            int slot=((i<SIDE?0:3)+(d<13*13?0:d<29*29?1:2))*8+phase;
            order[i]=slot;counts[slot]++;
        }
        int[] cursor=new int[48];
        int visible=0;for(int n:counts)visible+=n;
        double[] result=new double[48+(visible+96)*6];
        int p=48;
        for(int j=0;j<48;j++){result[j]=counts[j];cursor[j]=p;p+=counts[j]*6;}
        for(int i=0;i<N;i++){
            int id=order[i];if(id<0)continue;
            int at=cursor[id];cursor[id]+=6;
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
