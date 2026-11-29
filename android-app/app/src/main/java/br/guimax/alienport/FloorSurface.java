package br.guimax.alienport;
import java.util.*;

/** Bounded XY index of upward-facing (or reversed-winding) walkable render triangles.
 * Diagnostic ground sampling only, not Source collision or navigation.
 */
final class FloorSurface {
    private static final int CELL=256, MAX_REFS=500000;
    private final Map<Long,List<Triangle>> cells=new HashMap<>();
    private final List<Triangle> wide=new ArrayList<>();
    final int count;
    private static int cell(float v){return (int)Math.floor(v/CELL);}
    private static long key(int x,int y){return ((long)x<<32)|(y&0xffffffffL);}
    private static final class Triangle {
        final float x,y,z,ux,uy,uz,vx,vy,vz,inv;
        Triangle(float[] a,int i,float det){
            x=a[i];y=a[i+1];z=a[i+2];ux=a[i+3]-x;uy=a[i+4]-y;uz=a[i+5]-z;
            vx=a[i+6]-x;vy=a[i+7]-y;vz=a[i+8]-z;inv=1/det;
        }
        float height(float px,float py,float low,float high,float best){
            float dx=px-x,dy=py-y;
            float u=(dx*vy-dy*vx)*inv,v=(ux*dy-uy*dx)*inv;
            if(u<-.0001f||v<-.0001f||u+v>1.0001f)return best;
            float h=z+u*uz+v*vz;
            return h>=low&&h<=high&&h>best?h:best;
        }
    }
    FloorSurface(float[] xyz){
        int total=0,refs=0;
        for(int i=0;i+8<xyz.length;i+=9){
            float ux=xyz[i+3]-xyz[i],uy=xyz[i+4]-xyz[i+1],uz=xyz[i+5]-xyz[i+2];
            float vx=xyz[i+6]-xyz[i],vy=xyz[i+7]-xyz[i+1],vz=xyz[i+8]-xyz[i+2];
            float nx=uy*vz-uz*vy,ny=uz*vx-ux*vz,nz=ux*vy-uy*vx;
            if(!Float.isFinite(nz)||Math.abs(nz)<.001f||nz*nz<.5f*(nx*nx+ny*ny+nz*nz))continue;
            Triangle t=new Triangle(xyz,i,nz);total++;
            int x0=cell(Math.min(t.x,Math.min(t.x+t.ux,t.x+t.vx))),x1=cell(Math.max(t.x,Math.max(t.x+t.ux,t.x+t.vx)));
            int y0=cell(Math.min(t.y,Math.min(t.y+t.uy,t.y+t.vy))),y1=cell(Math.max(t.y,Math.max(t.y+t.uy,t.y+t.vy)));
            long n=(long)(x1-x0+1)*(y1-y0+1);
            if(n>64||refs+n>MAX_REFS){wide.add(t);continue;}
            refs+=(int)n;
            for(int x=x0;x<=x1;x++)for(int y=y0;y<=y1;y++)cells.computeIfAbsent(key(x,y),k->new ArrayList<>()).add(t);
        }
        count=total;
    }
    float height(float x,float y,float low,float high){
        float best=Float.NEGATIVE_INFINITY;
        List<Triangle> local=cells.get(key(cell(x),cell(y)));
        if(local!=null)for(Triangle t:local)best=t.height(x,y,low,high,best);
        for(Triangle t:wide)best=t.height(x,y,low,high,best);
        return best;
    }
}
