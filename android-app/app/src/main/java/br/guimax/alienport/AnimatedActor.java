package br.guimax.alienport;
import android.opengl.GLES30;
import java.nio.*;

/** Diagnostic playback of a small CPU-baked original animation. */
final class AnimatedActor {
    private final ActorPreview data;
    private final FloatBuffer positions,uv;
    private final float scale;
    private int vao,vbo,uvbo,lastFrame=-1;
    private long start,transitionStart;
    private boolean wasMoving,blendActive;
    private final float[] previous,current;
    private boolean active;
    AnimatedActor(ActorPreview data,float scale){
        this.data=data;this.scale=scale;
        previous=new float[data.triangles*9];current=new float[previous.length];
        positions=buffer(data.triangles*9);uv=buffer(data.uv.length);uv.put(data.uv).flip();
    }
    private static FloatBuffer buffer(int n){return ByteBuffer.allocateDirect(n*4).order(ByteOrder.nativeOrder()).asFloatBuffer();}
    void prepare(){
        int[] a=new int[1];GLES30.glGenVertexArrays(1,a,0);vao=a[0];GLES30.glBindVertexArray(vao);
        GLES30.glGenBuffers(1,a,0);vbo=a[0];GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vbo);
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,positions.capacity()*4,null,GLES30.GL_DYNAMIC_DRAW);
        GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,12,0);GLES30.glEnableVertexAttribArray(0);
        GLES30.glGenBuffers(1,a,0);uvbo=a[0];GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,uvbo);
        uv.position(0);GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,data.uv.length*4,uv,GLES30.GL_STATIC_DRAW);
        GLES30.glVertexAttribPointer(1,3,GLES30.GL_FLOAT,false,12,0);GLES30.glEnableVertexAttribArray(1);
        GLES30.glBindVertexArray(0);lastFrame=-1;
    }
    void toggle(){active=!active;start=System.nanoTime();lastFrame=-1;blendActive=false;wasMoving=false;}
    boolean transitioning(){return blendActive;}
    boolean active(){return active;}
    void draw(float x,float y,float z,float yaw,boolean moving){
        if(!active)return;
        long now=System.nanoTime();
        if(moving!=wasMoving){
            if(lastFrame>=0){System.arraycopy(current,0,previous,0,current.length);transitionStart=now;blendActive=true;}
            wasMoving=moving;start=now;
        }
        int frame=moving?(int)(((now-start)*1e-9*data.fps)%data.frames):(data.idle?data.frames:0);
        float blend=blendActive?Math.min(1,(now-transitionStart)/160000000f):1;
        boolean refresh=blendActive||frame!=lastFrame;
        double angle=Math.toRadians(yaw);float c=(float)Math.cos(angle),s=(float)Math.sin(angle);
        int count=data.triangles*9,off=frame*count;
        GLES30.glBindVertexArray(vao);
        // Constant generic attributes use the same transform shader as static instances.
        GLES30.glVertexAttrib3f(2,c,s,0);
        GLES30.glVertexAttrib3f(3,-s,c,0);
        GLES30.glVertexAttrib3f(4,0,0,1);
        GLES30.glVertexAttrib3f(5,x,y,z);
        if(refresh){
            positions.clear();
            for(int i=0;i<count;i++){
                float value=data.xyz[off+i]*scale;
                current[i]=blend>=1?value:previous[i]+(value-previous[i])*blend;
                positions.put(current[i]);
            }
            if(blend>=1)blendActive=false;
            positions.flip();
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vbo);
            GLES30.glBufferSubData(GLES30.GL_ARRAY_BUFFER,0,count*4,positions);
        }
        GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,count/3);
        if(lastFrame<0)android.util.Log.i("AlienPortActor","clip="+data.clip+" frames="+data.frames+" triangles="+data.triangles);
        lastFrame=frame;
    }
}
