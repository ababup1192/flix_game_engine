/** 撮影用の気象条件。風速を積分した位置がフレームレートやシークに依存しないようにする。 */
final class Weather {
    static double[] at(double t, boolean fast, int style) {
        double phase=t*.86;
        double gust=Math.sin(phase);
        double wx=2.1+4.7*gust, wz=1.1*Math.cos(phase);
        double dx=2.1*t+4.7*(1-Math.cos(phase))/.86, dz=1.1*gust/.86;
        double elevation=.145+.077*Math.cos(.62*t);
        double angle=-.20+.16*Math.sin(.48*t);
        double cloud=.365+.144*Math.sin(.7*t-.9);
        return new double[] {
            1,style,fast ? 1 : 0,1, wx,wz,dx,dz,
            Math.sin(angle)*Math.cos(elevation),Math.sin(elevation),Math.cos(angle)*Math.cos(elevation),1.05-.17*cloud,
            cloud,.39+.21*cloud,17+4*gust,0,
            2*Math.sin(t),3.1,.46,.88, .91+.09*Math.cos(t),.46,1.51,.014
        };
    }
}
