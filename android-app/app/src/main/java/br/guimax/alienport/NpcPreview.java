package br.guimax.alienport;
import java.util.*;

/** Optional local simulation. Authored spawner locations, not Source I/O or AI. */
final class NpcPreview {
    private final FloorSurface floor;
    private final BspCollision collision;
    private final List<BspMetadata.NpcSpawn> spawns;
    final List<ActorMotion> actors=new ArrayList<>();
    boolean enabled;
    int authoredCount;
    private NpcNavigation navigation;
    private static final class Route {float wait;float[] next;}
    private final Map<ActorMotion,Route> routes=new IdentityHashMap<>();
    NpcPreview(FloorSurface floor,BspCollision collision,List<BspMetadata.NpcSpawn> spawns){
        this.floor=floor;this.collision=collision;this.spawns=spawns;
    }
    int activate(float x,float y,float z){return activate(x,y,z,Collections.emptyList());}
    int activate(float x,float y,float z,List<float[]> nodes){
        actors.clear();routes.clear();enabled=true;
        navigation=nodes.isEmpty()?null:new NpcNavigation(floor,collision,nodes,x,y,z);
        List<BspMetadata.NpcSpawn> ordered=new ArrayList<>(spawns);
        ordered.sort(Comparator.comparingDouble(s->Math.hypot(s.x-x,s.y-y)));
        for(BspMetadata.NpcSpawn s:ordered){
            if(actors.size()>=4)break;
            if(s.count==0||s.maxLive==0||Math.abs(s.z-z)>384||Math.hypot(s.x-x,s.y-y)>1800)continue;
            if(Math.hypot(s.x-x,s.y-y)<96)continue;
            ActorMotion m=new ActorMotion(floor,collision);
            if(m.spawn(s.x,s.y,s.z+48,s.yaw)&&clearSpawn(m))actors.add(m);
        }
        authoredCount=actors.size();
        if(actors.isEmpty()){
            List<float[]> candidates=new ArrayList<>(nodes);
            candidates.sort(Comparator.comparingDouble(p->Math.hypot(p[0]-x,p[1]-y)));
            for(float[] p:candidates){
                if(actors.size()>=4)break;
                double dist=Math.hypot(p[0]-x,p[1]-y);
                if(dist<180||dist>900||Math.abs(p[2]-48-z)>96)continue;
                boolean separated=true;
                for(ActorMotion m:actors)if(Math.hypot(m.x-p[0],m.y-p[1])<100)separated=false;
                if(!separated)continue;
                ActorMotion m=new ActorMotion(floor,collision);
                if(m.spawn(p[0],p[1],p[2],p[3]))actors.add(m);
            }
        }
        return actors.size();
    }
    private boolean clearSpawn(ActorMotion a){for(ActorMotion b:actors)if(Math.abs(a.z-b.z)<64&&Math.hypot(a.x-b.x,a.y-b.y)<64)return false;return true;}
    void disable(){enabled=false;actors.clear();routes.clear();navigation=null;authoredCount=0;}
    boolean update(float dt,ActorMotion player){
        boolean moving=false;
        routes.keySet().retainAll(actors);
        for(ActorMotion m:actors){
            float dx=player.x-m.x,dy=player.y-m.y;
            float dist=(float)Math.hypot(dx,dy);
            float vx=0,vy=0;
            if(dist>84&&dist<1200&&Math.abs(player.z-m.z)<128){
                vx=dx/dist;vy=dy/dist;
                if(navigation!=null){
                    Route r=routes.computeIfAbsent(m,k->new Route());r.wait-=Math.min(.05f,dt);
                    if(r.wait<=0||(r.next!=null&&Math.hypot(r.next[0]-m.x,r.next[1]-m.y)<18)){
                        r.next=navigation.waypoint(new float[]{m.x,m.y,m.z},new float[]{player.x,player.y,player.z});r.wait=.9f;
                    }
                    if(r.next!=null){float rx=r.next[0]-m.x,ry=r.next[1]-m.y,len=(float)Math.hypot(rx,ry);if(len>1){vx=rx/len;vy=ry/len;}}
                }
            }
            for(ActorMotion other:actors){
                if(other==m||Math.abs(other.z-m.z)>64)continue;
                float sx=m.x-other.x,sy=m.y-other.y,sep=(float)Math.hypot(sx,sy);
                if(sep<.01f){sx=actors.indexOf(m)<actors.indexOf(other)?-1:1;sy=0;sep=1;}
                if(sep<80){float strength=2f*(80-sep)/80;vx+=sx/sep*strength;vy+=sy/sep*strength;}
            }
            if(dist<70&&dist>.01){vx-=dx/dist;vy-=dy/dist;}
            float len=(float)Math.hypot(vx,vy);
            if(len>.04f)m.steer(.48f*Math.min(1,len),0,(float)Math.toDegrees(Math.atan2(vy,vx)));
            else m.stop();
            float x=m.x,y=m.y,z=m.z;m.update(dt,true);
            for(ActorMotion other:actors){
                if(other==m||Math.abs(other.z-m.z)>64)continue;
                double before=Math.hypot(x-other.x,y-other.y),after=Math.hypot(m.x-other.x,m.y-other.y);
                if(after<48&&after<before){m.x=x;m.y=y;m.z=z;break;}
            }
            moving|=Math.abs(m.x-x)+Math.abs(m.y-y)+Math.abs(m.z-z)>.01f;
        }
        return moving;
    }
}
