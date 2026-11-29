package br.guimax.alienport;
import java.util.*;

/** Local arcade test rules; not original game weapon data or AI. */
final class CombatPreview {
    static final int CAPACITY=24;
    private final BspCollision world;
    private final Map<ActorMotion,Integer> health=new IdentityHashMap<>();
    int life,ammo,reserve,kills;
    float cooldown,reload,hurt;
    CombatPreview(BspCollision world){this.world=world;reset();}
    void reset(){life=100;ammo=CAPACITY;reserve=96;kills=0;cooldown=reload=hurt=0;health.clear();}
    void startWave(){health.clear();}
    boolean reloading(){return reload>0;}
    void requestReload(){if(life>0&&reload<=0&&ammo<CAPACITY&&reserve>0)reload=1.2f;}
    boolean tick(float dt,ActorMotion player,List<ActorMotion> enemies){
        dt=Math.max(0,Math.min(.05f,dt));
        cooldown=Math.max(0,cooldown-dt);hurt=Math.max(0,hurt-dt);
        if(reload>0){reload-=dt;if(reload<=0){int n=Math.min(CAPACITY-ammo,reserve);ammo+=n;reserve-=n;reload=0;}}
        if(life>0&&hurt<=0)for(ActorMotion enemy:enemies){
            if(Math.abs(enemy.z-player.z)<48&&Math.hypot(enemy.x-player.x,enemy.y-player.y)<100&&clear(player,enemy)){
                life=Math.max(0,life-8);hurt=.85f;break;
            }
        }
        return life>0&&!enemies.isEmpty()||reload>0||cooldown>0;
    }
    private boolean clear(ActorMotion a,ActorMotion b){
        return world==null||world.fraction(a.x,a.y,a.z+32,b.x-a.x,b.y-a.y,b.z-a.z,0)>.98f;
    }
    // Virtual aiming ray tested against a simplified enemy radius and BSP brushes.
    float shoot(ActorMotion player,List<ActorMotion> enemies){
        if(life<=0||cooldown>0||reload>0||ammo<=0)return -1;
        ammo--;cooldown=.16f;
        double angle=Math.toRadians(player.yaw);
        float dx=(float)Math.cos(angle),dy=(float)Math.sin(angle),range=600;
        if(world!=null)range*=world.fraction(player.x,player.y,player.z+32,dx*range,dy*range,0,0);
        ActorMotion hit=null;float nearest=range;
        for(ActorMotion enemy:enemies){
            if(Math.abs(enemy.z-player.z)>48)continue;
            float x=enemy.x-player.x,y=enemy.y-player.y,t=x*dx+y*dy;
            float perpendicular=x*x+y*y-t*t;
            if(t<=0||perpendicular>36*36)continue;
            float entry=Math.max(0,t-(float)Math.sqrt(Math.max(0,36*36-perpendicular)));
            if(entry<nearest){nearest=entry;hit=enemy;}
        }
        if(hit!=null){
            int hp=health.getOrDefault(hit,60)-20;
            if(hp<=0){health.remove(hit);enemies.remove(hit);kills++;}
            else health.put(hit,hp);
        }
        return nearest;
    }
    String hud(int enemies){return "VIDA "+life+"  |  MUNIÇÃO "+ammo+"/"+reserve+"  |  DRONES "+enemies+"  |  ABATES "+kills+(life==0?"  |  FIM":reload>0?"  |  RECARREGANDO":"");}
}
