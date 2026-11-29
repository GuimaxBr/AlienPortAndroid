package br.guimax.alienport;
import java.util.*;

/** Small diagnostic navigation graph from map point candidates. Not Source AIN/AI. */
final class NpcNavigation {
    private static final int MAX_NODES=64, NEIGHBORS=6;
    private final FloorSurface floor;
    private final BspCollision collision;
    private final List<float[]> nodes=new ArrayList<>();
    private float[][] edges;
    NpcNavigation(FloorSurface floor,BspCollision collision,List<float[]> candidates,float x,float y,float z){
        this.floor=floor;this.collision=collision;
        List<float[]> ordered=new ArrayList<>(candidates);
        ordered.sort(Comparator.comparingDouble(p->Math.hypot(p[0]-x,p[1]-y)));
        for(float[] p:ordered){
            if(nodes.size()>=MAX_NODES)break;
            if(Math.hypot(p[0]-x,p[1]-y)>2000||Math.abs(p[2]-48-z)>384)continue;
            float h=floor.height(p[0],p[1],p[2]-192,p[2]+8);
            if(!Float.isFinite(h)||collision!=null&&collision.occupied(p[0],p[1],h+24,10))continue;
            boolean duplicate=false;
            for(float[] n:nodes)if(Math.abs(n[2]-h)<32&&Math.hypot(n[0]-p[0],n[1]-p[1])<48){duplicate=true;break;}
            if(!duplicate)nodes.add(new float[]{p[0],p[1],h});
        }
    }
    static float distance(float[] a,float[] b){return (float)Math.hypot(a[0]-b[0],a[1]-b[1]);}
    boolean clear(float[] a,float[] b){
        float len=distance(a,b);
        if(len>420||Math.abs(a[2]-b[2])>160)return false;
        int steps=Math.max(1,(int)Math.ceil(len/32));float last=a[2],x=a[0],y=a[1];
        for(int i=1;i<=steps;i++){
            float t=(float)i/steps,nx=a[0]+(b[0]-a[0])*t,ny=a[1]+(b[1]-a[1])*t;
            float h=floor.height(nx,ny,last-48,last+18);
            if(!Float.isFinite(h))return false;
            if(collision!=null&&collision.fraction(x,y,last+24,nx-x,ny-y,h-last,10)<.98f)return false;
            x=nx;y=ny;last=h;
        }
        return Math.abs(last-b[2])<24;
    }
    private List<Integer> closest(float[] p){
        List<Integer> ids=new ArrayList<>();
        for(int i=0;i<nodes.size();i++)if(distance(p,nodes.get(i))<=420)ids.add(i);
        ids.sort(Comparator.comparingDouble(i->distance(p,nodes.get(i))));
        return ids.subList(0,Math.min(NEIGHBORS,ids.size()));
    }
    private void build(){
        if(edges!=null)return;
        int n=nodes.size();edges=new float[n][n];
        for(int i=0;i<n;i++){
            Arrays.fill(edges[i],Float.POSITIVE_INFINITY);
            for(int j:closest(nodes.get(i))){
                if(i!=j&&clear(nodes.get(i),nodes.get(j)))edges[i][j]=distance(nodes.get(i),nodes.get(j));
            }
        }
    }
    /** Returns the next useful point; null means no validated route. */
    float[] waypoint(float[] from,float[] target){
        if(clear(from,target))return target;
        build();int n=nodes.size();
        float[] cost=new float[n],end=new float[n];int[] first=new int[n];boolean[] visited=new boolean[n];
        Arrays.fill(cost,Float.POSITIVE_INFINITY);Arrays.fill(end,Float.POSITIVE_INFINITY);Arrays.fill(first,-1);
        for(int i:closest(from))if(distance(from,nodes.get(i))>16&&clear(from,nodes.get(i))){cost[i]=distance(from,nodes.get(i));first[i]=i;}
        for(int i:closest(target))if(clear(nodes.get(i),target))end[i]=distance(nodes.get(i),target);
        float best=Float.POSITIVE_INFINITY;int result=-1;
        for(int k=0;k<n;k++){
            int u=-1;for(int i=0;i<n;i++)if(!visited[i]&&(u<0||cost[i]<cost[u]))u=i;
            if(u<0||!Float.isFinite(cost[u])||cost[u]>=best)break;
            visited[u]=true;
            if(cost[u]+end[u]<best){best=cost[u]+end[u];result=first[u];}
            for(int v=0;v<n;v++)if(!visited[v]&&cost[u]+edges[u][v]<cost[v]){cost[v]=cost[u]+edges[u][v];first[v]=first[u];}
        }
        return result<0?null:nodes.get(result);
    }
}
