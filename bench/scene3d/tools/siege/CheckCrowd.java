package siege;
public final class CheckCrowd {
 static long closePairs(Crowd sim){
  // Rebuild after the solver. Count unordered ground pairs closer than a torso diameter.
  int[] head=new int[Crowd.W*Crowd.H],next=new int[Crowd.N];
  java.util.Arrays.fill(head,-1);
  long count=0;
  for(int i=0;i<Crowd.N;i++){
   if(sim.y[i]>.22)continue;
   int h=Crowd.cell(sim.x[i],sim.z[i]);
   for(int dz=-Crowd.W;dz<=Crowd.W;dz+=Crowd.W)for(int dx=-1;dx<=1;dx++)
    for(int j=head[h+dz+dx];j!=-1;j=next[j]){
     double x=sim.x[i]-sim.x[j],z=sim.z[i]-sim.z[j];
     if(x*x+z*z<.64*.64)count++;
    }
   next[i]=head[h];head[h]=i;
  }
  return count;
 }
 public static void main(String[] args){
  Crowd a=new Crowd(), queued=new Crowd();
  long overlaps=0, contacts=0;
  long time=System.nanoTime();
  for(int k=0;k<2520;k++){
    a.advance(k);
    queued.awaitFrame(k);
    if(!java.util.Arrays.equals(a.x,queued.x) || !java.util.Arrays.equals(a.y,queued.y) ||
       !java.util.Arrays.equals(a.z,queued.z) || !java.util.Arrays.equals(a.rival,queued.rival) ||
       a.melee()!=queued.melee())throw new AssertionError("asynchronous divergence at "+k);
    if(k<2519)queued.prepareNext(k+1);
    if(k%10==0)overlaps+=closePairs(a);
    for(int i=0;i<Crowd.N;i++){
      int j=a.rival[i];
      if(j>=0 && (a.rival[j]!=i || a.contact[j]!=a.contact[i] || a.lead[i]==a.lead[j] ||
          (i<Crowd.SIDE)==(j<Crowd.SIDE) || a.stagger[i]>0))throw new AssertionError("broken pair");
      if(a.last[i]==k)contacts++;
    }
    if(a.subject()>=0 && a.rival[a.subject()]<0)throw new AssertionError("camera lost subject");
    if(k%120==119){
      // Check every submitted soldier and the 96 banners in a wide view.
      double[] rows=a.pose(0,10,-160,0,0,1,0,1,0,2,16.0/9);
      int visible=0;
      for(int b=0;b<48;b++)visible+=(int)rows[b];
      if(rows.length!=48+6*(visible+96))throw new AssertionError("instance count");
      boolean[] seen=new boolean[Crowd.N];
      for(int at=48;at<rows.length;at+=6){
        int code=(int)rows[at+5],id=code%Crowd.N;
        if(code<0 || code/Crowd.N>14 || rows[at]!=a.x[id] || rows[at+2]!=a.z[id])
          throw new AssertionError("pose mismatch");
        if(at<48+6*visible){
          if(seen[id])throw new AssertionError("duplicate actor");
          seen[id]=true;
        }
      }
      double[] detail=a.detail(0,10,-160);
      if(detail.length!=4+16*(detail[0]+detail[1]+detail[2])+5*detail[3])throw new AssertionError("detail stride");
      int red=0, blue=0,alive=0;
      double middle=0;
      for(int i=0;i<a.N;i++){
        if(!Double.isFinite(a.x[i]+a.y[i]+a.z[i]))throw new AssertionError();
        if(i<a.SIDE && a.z[i]>0)red++;
        if(i>=a.SIDE && a.z[i]<0)blue++;
        if(a.target[i]>=0){middle+=a.z[i];alive++;}
      }
      if(k==2519 && (red<1000 || a.melee()==0 || a.blast()==0 || a.trampled()==0 || a.charged()==0))throw new AssertionError("missing encounters");
      System.out.printf("%d redIn=%d blueOut=%d front=%.1f engaged=%d melee=%d tossed=%d spells=%d orc=%d air=%d%n",k/30+1,red,blue,middle/alive,alive,a.melee(),a.thrown(),a.blast(),a.trampled(),a.airborne());
      if(k<780 && red!=0)throw new AssertionError("wall");
    }
  }
  if(contacts!=a.melee() || a.peakPairs()<100)throw new AssertionError("contact count");
  System.out.println("overlaps="+overlaps+" samples=252 peak="+a.peakPairs());
  System.out.printf("dual simulation check %.2fms%n",(System.nanoTime()-time)/2520e6);
 }
}
