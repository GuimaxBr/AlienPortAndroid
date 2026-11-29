package br.guimax.alienport;
import java.util.*;
public class NpcNavigationTest {
 static void rect(float[] a,int i,float x0,float y0,float x1,float y1){
  float[] v={x0,y0,0,x1,y0,0,x1,y1,0,x0,y0,0,x1,y1,0,x0,y1,0};
  System.arraycopy(v,0,a,i,18);
 }
 public static void main(String[] args){
  float[] xyz=new float[54];rect(xyz,0,-100,-100,0,100);rect(xyz,18,100,-100,200,100);rect(xyz,36,0,60,100,100);
  FloorSurface floor=new FloorSurface(xyz);
  float[] from={-50,0,0},target={150,0,0};
  NpcNavigation nav=new NpcNavigation(floor,null,Arrays.asList(new float[]{-20,80,48,0},new float[]{120,80,48,0}),from[0],from[1],from[2]);
  if(nav.clear(from,target))throw new AssertionError("unsupported shortcut");
  float[] next=nav.waypoint(from,target);
  if(next==null||next[0]!=-20||next[1]!=80)throw new AssertionError("detour");
  float[] next2=nav.waypoint(next,target);
  if(next2==null||next2[0]!=120||next2[1]!=80)throw new AssertionError("bridge");
  if(nav.waypoint(next2,target)!=target)throw new AssertionError("final path");
  System.out.println("Navigation detour fixture passed");
 }
}
