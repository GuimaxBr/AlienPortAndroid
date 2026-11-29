package br.guimax.alienport;
import java.nio.*;
import java.nio.charset.StandardCharsets;
public class NpcPreviewTest {
 public static void main(String[] args){
  byte[] entities=("{\"classname\" \"asw_spawner\" \"origin\" \"300 0 0\" \"NumAliens\" \"5\" \"MaxLiveAliens\" \"3\"}"+
   "{\"classname\" \"asw_drone\" \"origin\" \"400 0 0\"}"+
   "{\"classname\" \"asw_spawner\" \"origin\" \"500 0 0\" \"NumAliens\" \"0\"}").getBytes(StandardCharsets.UTF_8);
  ByteBuffer b=ByteBuffer.allocate(1036+entities.length).order(ByteOrder.LITTLE_ENDIAN);
  b.putInt(0,0x50534256);b.putInt(8,1036);b.putInt(12,entities.length);b.position(1036);b.put(entities);
  BspMetadata m=BspMetadata.read(b.array());
  if(m.npcSpawns.size()!=3||m.npcSpawns.get(0).count!=5||!m.npcSpawns.get(1).direct)throw new AssertionError("metadata");
  FloorSurface floor=new FloorSurface(new float[]{-100,-100,0,600,-100,0,600,100,0,-100,-100,0,600,100,0,-100,100,0});
  ActorMotion player=new ActorMotion(floor,null);
  if(!player.spawn(0,0,48,0))throw new AssertionError("spawn");
  NpcPreview npc=new NpcPreview(floor,null,m.npcSpawns);
  if(npc.activate(0,0,0)!=2)throw new AssertionError("activate");
  for(int i=0;i<60;i++)npc.update(1f/60,player);
  if(npc.actors.get(0).x>=250)throw new AssertionError("chase");
  for(int i=0;i<300;i++)npc.update(1f/60,player);
  double nearest=Double.POSITIVE_INFINITY;
  for(ActorMotion a:npc.actors)nearest=Math.min(nearest,Math.hypot(a.x-player.x,a.y-player.y));
  if(nearest<65||nearest>100)throw new AssertionError("stop distance "+nearest);
  npc.disable();if(npc.enabled||!npc.actors.isEmpty())throw new AssertionError("disable");
  System.out.println("NPC metadata and simulation fixtures passed");
 }
}
