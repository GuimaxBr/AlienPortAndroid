package br.guimax.alienport;
import java.util.*;
public class SpatialGridTest {
 public static void main(String[] args){
  SpatialGrid<Integer> g=new SpatialGrid<>();List<Integer> out=new ArrayList<>();
  for(int x=-20;x<=20;x++)for(int y=-20;y<=20;y++)g.add(x*512,y*512,(x+20)*41+y+20);
  g.query(-1,-1,20,out);
  if(!out.contains(840)||out.size()>4)throw new AssertionError(out.toString());
  g.query(0,0,Float.POSITIVE_INFINITY,out);
  if(out.size()!=1681)throw new AssertionError();
  System.out.println("Spatial grid fixtures passed");
 }
}
