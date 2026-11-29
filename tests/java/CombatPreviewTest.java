package br.guimax.alienport;
import java.util.*;
public class CombatPreviewTest {
 static void check(boolean ok){if(!ok)throw new AssertionError();}
 public static void main(String[] args){
  FloorSurface f=new FloorSurface(new float[]{-100,-100,0,600,-100,0,600,100,0,-100,-100,0,600,100,0,-100,100,0});
  ActorMotion p=new ActorMotion(f,null),a=new ActorMotion(f,null),b=new ActorMotion(f,null);
  check(p.spawn(0,0,48,0)&&a.spawn(150,0,48,0)&&b.spawn(220,0,48,0));
  List<ActorMotion> list=new ArrayList<>(Arrays.asList(a,b));
  CombatPreview c=new CombatPreview(null);
  for(int i=0;i<3;i++){check(c.shoot(p,list)>=0);check(c.shoot(p,list)<0);for(int j=0;j<4;j++)c.tick(.05f,p,list);}
  check(c.ammo==21&&list.size()==1&&c.kills==1);
  c.requestReload();check(c.shoot(p,list)<0);
  for(int j=0;j<25;j++)c.tick(.05f,p,list);
  check(c.ammo==24&&c.reserve==93);
  b.x=84;c.tick(.05f,p,list);check(c.life==92);
  c.tick(.05f,p,list);check(c.life==92);
  c.reset();check(c.life==100&&c.ammo==24&&c.kills==0);
  NpcPreview n=new NpcPreview(f,null,Arrays.asList(new BspMetadata.NpcSpawn(200,0,0,0,true,1,1),new BspMetadata.NpcSpawn(300,0,0,0,true,1,1)));
  check(n.activate(0,0,0)==2);
  for(int i=0;i<400;i++)n.update(1f/60,p);
  ActorMotion x=n.actors.get(0),y=n.actors.get(1);
  check(Math.hypot(x.x-y.x,x.y-y.y)>=47.9);
  System.out.println("Combat and separation fixtures passed");
 }
}
