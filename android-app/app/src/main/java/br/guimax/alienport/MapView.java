package br.guimax.alienport;

import android.content.Context;
import android.opengl.GLES30;
import android.opengl.GLSurfaceView;
import android.opengl.Matrix;
import android.view.MotionEvent;
import java.nio.*;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

public final class MapView extends GLSurfaceView {
    private final Scene scene;
    private float lastX, lastY;
    public MapView(Context context, float[] xyz) {
        super(context);
        setEGLContextClientVersion(3);
        scene = new Scene(xyz);
        setRenderer(scene);
        setRenderMode(RENDERMODE_WHEN_DIRTY);
    }
    @Override public boolean onTouchEvent(MotionEvent event) {
        if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
            lastX = event.getX(); lastY = event.getY(); return true;
        }
        if (event.getActionMasked() == MotionEvent.ACTION_MOVE) {
            final float dx = event.getX() - lastX, dy = event.getY() - lastY;
            lastX = event.getX(); lastY = event.getY();
            queueEvent(() -> { scene.yaw += dx * .4f; scene.pitch = Math.max(-85, Math.min(85, scene.pitch + dy * .4f)); });
            requestRender();
        }
        return true;
    }
    private static final class Scene implements Renderer {
        private final FloatBuffer vertices;
        private final int count;
        private int program, vao, vbo, mvp;
        private float yaw = 30, pitch = -35;
        private final float[] projection = new float[16];
        Scene(float[] xyz) {
            count = xyz.length / 3;
            float[] min = {Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY};
            float[] max = {Float.NEGATIVE_INFINITY,Float.NEGATIVE_INFINITY,Float.NEGATIVE_INFINITY};
            for (int i = 0; i < xyz.length; i++) { int a = i % 3; min[a] = Math.min(min[a], xyz[i]); max[a] = Math.max(max[a], xyz[i]); }
            float extent = Math.max(1, Math.max(max[0]-min[0], Math.max(max[1]-min[1], max[2]-min[2])));
            for (int i = 0; i < xyz.length; i++) { int a = i % 3; xyz[i] = (xyz[i] - (min[a]+max[a])*.5f) / extent * 2; }
            vertices = ByteBuffer.allocateDirect(xyz.length * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            vertices.put(xyz).position(0);
        }
        private int shader(int type, String src) {
            int s = GLES30.glCreateShader(type);
            GLES30.glShaderSource(s, src); GLES30.glCompileShader(s);
            int[] ok = new int[1]; GLES30.glGetShaderiv(s, GLES30.GL_COMPILE_STATUS, ok, 0);
            if (ok[0] == 0) throw new IllegalStateException(GLES30.glGetShaderInfoLog(s));
            return s;
        }
        @Override public void onSurfaceCreated(GL10 gl, EGLConfig config) {
            GLES30.glClearColor(.035f,.05f,.07f,1);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);
            int vs = shader(GLES30.GL_VERTEX_SHADER, "#version 300 es\nlayout(location=0) in vec3 p; uniform mat4 m; void main(){gl_Position=m*vec4(p,1.0);}");
            int fs = shader(GLES30.GL_FRAGMENT_SHADER, "#version 300 es\nprecision mediump float; out vec4 c; void main(){c=vec4(.25,.85,.72,1.0);}");
            program = GLES30.glCreateProgram();
            GLES30.glAttachShader(program,vs); GLES30.glAttachShader(program,fs); GLES30.glLinkProgram(program);
            int[] a = new int[1]; GLES30.glGetProgramiv(program,GLES30.GL_LINK_STATUS,a,0);
            if (a[0] == 0) throw new IllegalStateException(GLES30.glGetProgramInfoLog(program));
            GLES30.glDeleteShader(vs); GLES30.glDeleteShader(fs);
            mvp = GLES30.glGetUniformLocation(program,"m");
            GLES30.glGenVertexArrays(1,a,0); vao=a[0]; GLES30.glBindVertexArray(vao);
            GLES30.glGenBuffers(1,a,0); vbo=a[0]; GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vbo);
            vertices.position(0);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,count*12,vertices,GLES30.GL_STATIC_DRAW);
            GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,12,0); GLES30.glEnableVertexAttribArray(0);
        }
        @Override public void onSurfaceChanged(GL10 gl,int w,int h) {
            GLES30.glViewport(0,0,w,h); Matrix.perspectiveM(projection,0,50,(float)w/Math.max(1,h),.1f,20);
        }
        @Override public void onDrawFrame(GL10 gl) {
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
            float[] model=new float[16], combined=new float[16];
            Matrix.setIdentityM(model,0); Matrix.translateM(model,0,0,0,-4);
            Matrix.rotateM(model,0,pitch,1,0,0); Matrix.rotateM(model,0,yaw,0,0,1);
            Matrix.multiplyMM(combined,0,projection,0,model,0);
            GLES30.glUseProgram(program); GLES30.glUniformMatrix4fv(mvp,1,false,combined,0);
            GLES30.glBindVertexArray(vao); GLES30.glDrawArrays(GLES30.GL_LINES,0,count);
        }
    }
}
