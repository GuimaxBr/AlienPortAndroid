package br.guimax.alienport;
import java.util.*;

/** Conservative XY cell index; precise radius/frustum filtering remains with caller. */
final class SpatialGrid<T> {
    private static final int CELL=512;
    private final Map<Long,List<T>> cells=new HashMap<>();
    private final List<T> all=new ArrayList<>();
    private static int cell(float v){return (int)Math.floor(v/CELL);}
    private static long key(int x,int y){return ((long)x<<32)|(y&0xffffffffL);}
    void add(float x,float y,T value){
        all.add(value);
        cells.computeIfAbsent(key(cell(x),cell(y)),k->new ArrayList<>()).add(value);
    }
    void query(float x,float y,float radius,List<T> out){
        out.clear();
        if(!Float.isFinite(radius)||radius>16384){out.addAll(all);return;}
        int x0=cell(x-radius),x1=cell(x+radius),y0=cell(y-radius),y1=cell(y+radius);
        long area=(long)(x1-x0+1)*(y1-y0+1);
        if(area>cells.size()*2L){out.addAll(all);return;}
        for(int i=x0;i<=x1;i++)for(int j=y0;j<=y1;j++){
            List<T> entries=cells.get(key(i,j));if(entries!=null)out.addAll(entries);
        }
    }
}
