package br.guimax.alienport;

import android.opengl.GLES30;
import android.util.Log;
import java.nio.*;
import java.util.*;

/** One GPU mesh per model; nearest placements selected within a fixed draw budget. */
final class InstancedProps {
    private int triangleBudget=200000;
    private final SpatialGrid<Item> spatial=new SpatialGrid<>();
    private final ArrayList<Item> candidates=new ArrayList<>();
    private float maxRadius;
    void setBudget(int value){triangleBudget=Math.max(50000,Math.min(350000,value));}
    private final float scale;
    private final ViewFrustum frustum=new ViewFrustum();
    private final float[] center;
    private final ArrayList<Group> groups=new ArrayList<>();
    private final ArrayList<Item> items=new ArrayList<>(), visible=new ArrayList<>();
    private final FloatBuffer transforms;
    private int lastCount=-1,lastTriangles=-1;
    private static final class Group {
        final PropInstances.Model mesh;
        final ArrayList<PropInstances.Placement> selected=new ArrayList<>();
        int vao,positions,uv,instances;
        Group(PropInstances.Model mesh){this.mesh=mesh;}
    }
    private static final class Item {
        final Group group;
        final PropInstances.Placement placement;
        float distance;
        Item(Group g,PropInstances.Placement p){group=g;placement=p;}
    }
    InstancedProps(PropInstances data,float scale,float[] center){
        this.scale=scale;this.center=center.clone();
        int max=1;
        for(PropInstances.Model mesh:data.models){
            Group g=new Group(mesh);groups.add(g);
            max=Math.max(max,mesh.placements.size());
            maxRadius=Math.max(maxRadius,mesh.radius);
            for(PropInstances.Placement p:mesh.placements){Item item=new Item(g,p);items.add(item);spatial.add(p.matrix[9],p.matrix[10],item);}
        }
        transforms=ByteBuffer.allocateDirect(max*48).order(ByteOrder.nativeOrder()).asFloatBuffer();
    }
    private static FloatBuffer buffer(float[] a,float factor){
        FloatBuffer b=ByteBuffer.allocateDirect(a.length*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        for(float v:a)b.put(v*factor);
        b.flip();return b;
    }
    void prepare(){
        int[] ids=new int[3],v=new int[1];
        for(Group g:groups){
            GLES30.glGenVertexArrays(1,v,0);g.vao=v[0];GLES30.glBindVertexArray(g.vao);
            GLES30.glGenBuffers(3,ids,0);g.positions=ids[0];g.uv=ids[1];g.instances=ids[2];
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,g.positions);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,g.mesh.xyz.length*4,buffer(g.mesh.xyz,scale),GLES30.GL_STATIC_DRAW);
            GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,12,0);GLES30.glEnableVertexAttribArray(0);
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,g.uv);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,g.mesh.uv.length*4,buffer(g.mesh.uv,1),GLES30.GL_STATIC_DRAW);
            GLES30.glVertexAttribPointer(1,3,GLES30.GL_FLOAT,false,12,0);GLES30.glEnableVertexAttribArray(1);
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,g.instances);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,Math.max(1,g.mesh.placements.size())*48,null,GLES30.GL_DYNAMIC_DRAW);
            for(int a=0;a<4;a++){
                GLES30.glVertexAttribPointer(a+2,3,GLES30.GL_FLOAT,false,48,a*12);
                GLES30.glEnableVertexAttribArray(a+2);GLES30.glVertexAttribDivisor(a+2,1);
            }
        }
        GLES30.glBindVertexArray(0);
    }
    void draw(int mode,float x,float y,float z,float zoom,float aspect,boolean cut,float[] clipMatrix){
        frustum.update(clipMatrix);
        if(items.isEmpty())return;
        float wx=(mode==0?0:x)/scale+center[0],wy=(mode==0?0:y)/scale+center[1],wz=(mode==0?0:z)/scale+center[2];
        float range=mode==0?Float.POSITIVE_INFINITY:mode==2?zoom*Math.max(1,aspect)*1.15f:2200;
        visible.clear();
        for(Group g:groups)g.selected.clear();
        spatial.query(wx,wy,range+maxRadius,candidates);
        for(Item item:candidates){
            float[] m=item.placement.matrix;
            float dx=m[9]-wx,dy=m[10]-wy,dz=m[11]-wz;
            float r=range+item.group.mesh.radius;
            if(mode==2&&cut&&dz-item.group.mesh.radius>64)continue;
            float d=dx*dx+dy*dy+dz*dz;
            if(d>r*r)continue;
            if(!frustum.intersects((m[9]-center[0])*scale,(m[10]-center[1])*scale,(m[11]-center[2])*scale,item.group.mesh.radius*scale))continue;
            item.distance=d;visible.add(item);
        }
        visible.sort(Comparator.comparingDouble(i->i.distance));
        int count=0,triangles=0;
        for(Item item:visible){
            int n=item.group.mesh.triangles();
            if(n>triangleBudget-triangles)continue;
            item.group.selected.add(item.placement);count++;triangles+=n;
        }
        for(Group g:groups){
            if(g.selected.isEmpty())continue;
            transforms.clear();
            for(PropInstances.Placement p:g.selected){
                transforms.put(p.matrix,0,9);
                for(int a=0;a<3;a++)transforms.put((p.matrix[9+a]-center[a])*scale);
            }
            transforms.flip();
            GLES30.glBindVertexArray(g.vao);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,g.instances);
            GLES30.glBufferSubData(GLES30.GL_ARRAY_BUFFER,0,g.selected.size()*48,transforms);
            GLES30.glDrawArraysInstanced(GLES30.GL_TRIANGLES,0,g.mesh.xyz.length/3,g.selected.size());
        }
        if(lastCount!=count||lastTriangles!=triangles){
            Log.i("AlienPortProps","mode="+mode+" visible="+count+" triangles="+triangles+" available="+items.size()+" candidates="+candidates.size()+" budget="+triangleBudget);
            lastCount=count;lastTriangles=triangles;
        }
    }
}
