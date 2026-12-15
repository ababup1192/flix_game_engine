package siege;
public final class CheckCrowd {
 public static void main(String[] args){
  Crowd a=new Crowd();
  long time=System.nanoTime();
  for(int k=0;k<2520;k++){
    a.advance(k);
    if(k%120==119){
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
  System.out.printf("tick %.2fms%n",(System.nanoTime()-time)/2520e6);
 }
}
