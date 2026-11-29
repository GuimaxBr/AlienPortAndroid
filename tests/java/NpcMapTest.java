package br.guimax.alienport;
import java.nio.file.*;
public class NpcMapTest {
 public static void main(String[] args)throws Exception{
  for(String file:args){
   byte[] data=Files.readAllBytes(Paths.get(file));
   BspMetadata meta=BspMetadata.read(data);
   FloorSurface floor=new FloorSurface(SourceFiles.bspTriangles(data));
   BspCollision collision=BspCollision.read(data);
   ActorMotion player=new ActorMotion(floor,collision);
   boolean spawned=false;
   if(meta.spawn!=null)spawned=player.spawn(meta.spawn[0],meta.spawn[1],meta.spawn[2],meta.spawn[3]);
   if(!spawned)for(float[] p:meta.cameraPoints)if(player.spawn(p[0],p[1],p[2],p[3])){spawned=true;break;}
   if(!spawned)throw new AssertionError("no supported player spawn");
   NpcPreview npc=new NpcPreview(floor,collision,meta.npcSpawns);
   int count=npc.activate(player.x,player.y,player.z,meta.cameraPoints);
   int moved=0;
   double minGap=Double.POSITIVE_INFINITY;
   for(int i=0;i<180;i++){
    if(npc.update(1f/60,player))moved++;
    for(int a=0;a<npc.actors.size();a++)for(int b=a+1;b<npc.actors.size();b++){
     ActorMotion x=npc.actors.get(a),y=npc.actors.get(b);
     if(Math.abs(x.z-y.z)<64)minGap=Math.min(minGap,Math.hypot(x.x-y.x,x.y-y.y));
    }
   }
   System.out.println("LOCAL NPC MAP: "+Paths.get(file).getFileName()+" points="+meta.npcSpawns.size()+" activated="+count+" authored="+npc.authoredCount+" fallback="+(count-npc.authoredCount)+" motion_ticks="+moved+" floor_triangles="+floor.count+" min_gap="+minGap);
   System.out.println("LOCAL MAP IO: "+Paths.get(file).getFileName()+" classes="+meta.entityClasses.size()+" outputs="+meta.entityOutputs.size()+" volumes="+meta.triggerVolumes.size());
   int doorBrushes=0,decodedDoors=0,doorTriangles=0; java.util.Map<String,Integer> doorClasses=new java.util.TreeMap<>();
   for(BspMetadata.DoorDef d:meta.doorDefs){
    doorClasses.merge(d.cls,1,Integer::sum);
    System.out.println("LOCAL DOOR MODEL: "+d.cls+" "+d.model+" flags="+d.spawnFlags);
    if(d.modelIndex>0){doorBrushes++;try{
     SourceFiles.Mesh mesh=SourceFiles.bspModelMesh(data,d.modelIndex,null,null);
     decodedDoors++;doorTriangles+=mesh.xyz.length/9;
    }catch(java.io.IOException ex){System.out.println("DOOR MESH SKIP: "+d.modelIndex+" "+ex.getMessage());}}
   }
   System.out.println("LOCAL DOORS: "+Paths.get(file).getFileName()+" count="+meta.doorDefs.size()+" classes="+doorClasses+" brush="+doorBrushes+" decoded="+decodedDoors+" triangles="+doorTriangles);
   if(meta.entityOutputs.isEmpty()||meta.entityClasses.isEmpty())throw new AssertionError("map I/O metadata missing");
   if(count>4||meta.npcSpawns.isEmpty())throw new AssertionError("spawn cap or metadata");
  }
 }
}
