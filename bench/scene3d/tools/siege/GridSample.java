package siege;

import java.util.Arrays;

/** Read-only snapshot benchmark. Never change solver order to measure neighborhood queries. */
public final class GridSample {
    final Crowd sim=new Crowd();
    public void advance(int frame){sim.advance(frame);}
    public double[] xs(){return sim.x.clone();}
    public double[] zs(){return sim.z.clone();}
    public long checkedTime(int expected,int actual){
        if(expected!=actual)throw new AssertionError("grid count mismatch");
        return System.nanoTime();
    }
    public int javaCount(){
        int[] heads=sim.heads, next=sim.next;
        double[] x=sim.x,z=sim.z;
        Arrays.fill(heads,-1);
        for(int i=0;i<Crowd.N;i++){
            int h=Crowd.cell(x[i],z[i]);
            next[i]=heads[h];heads[h]=i;
        }
        int count=0;
        for(int i=0;i<Crowd.N;i++){
            int h=Crowd.cell(x[i],z[i]);
            for(int dz=-Crowd.W;dz<=Crowd.W;dz+=Crowd.W)for(int dx=-1;dx<=1;dx++)
                for(int j=heads[h+dz+dx];j!=-1;j=next[j]){
                    double a=x[i]-x[j],b=z[i]-z[j];
                    if(i>j && a*a+b*b<=1.34*1.34)count++;
                }
        }
        return count;
    }
}
