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
    private final FootstepAudio audio;
    private float lastX, lastY;
    public MapView(Context context, float[] xyz, float[] triangles, float[] spawn, float[] uv, byte[] atlas, BspCollision collision, java.util.List<float[]> points, PropInstances instances,float[] lightUV,byte[] lightRGB,ActorPreview actor,ActorPreview marine,BspMetadata metadata) {
        super(context);
        setEGLContextClientVersion(3);
        setEGLConfigChooser(8,8,8,0,16,0);
        audio=actor==null&&marine==null?null:new FootstepAudio(context);
        scene = new Scene(xyz, triangles, spawn, uv, atlas, collision,points,instances,lightUV,lightRGB,actor,marine,audio,metadata,this::requestRender);
        setRenderer(scene);
        setRenderMode(RENDERMODE_WHEN_DIRTY);
    }
    @Override public void onPause(){if(audio!=null)audio.pause();super.onPause();}
    @Override public void onResume(){super.onResume();if(audio!=null)audio.resume();}
    public void releaseAudio(){if(audio!=null)audio.release();}
    public void toggleMode() {
        queueEvent(() -> scene.solid = scene.triangleCount > 0 && !scene.solid);
        requestRender();
    }
    public void setCameraMode(int mode) {
        queueEvent(() -> {scene.mode=mode;});
        requestRender();
    }
    public void setCollision(boolean enabled) {
        queueEvent(() -> scene.collide=enabled);
        requestRender();
    }
    public void nextPoint() {
        queueEvent(() -> scene.nextPoint());
        requestRender();
    }
    public void toggleCut() {
        queueEvent(() -> scene.cut=!scene.cut);
        requestRender();
    }
    public void toggleLight() {
        queueEvent(() -> scene.originalLight=!scene.originalLight);requestRender();
    }
    public void toggleActor(){queueEvent(scene::toggleActor);requestRender();}
    public void steerActor(float forward,float right){queueEvent(()->{if(scene.actorReady&&scene.actor!=null&&scene.actor.active()&&(!scene.playing||scene.combat.life>0)){scene.motion.steer(forward,right,scene.lookYaw);if(scene.aimHeld)scene.motion.yaw=scene.aimYaw;}});requestRender();}
    public void aimActor(float forward,float right){queueEvent(()->scene.aim(forward,right));requestRender();}
    public String combatHud(){return scene.hud;}
    public void fire(){queueEvent(scene::fire);requestRender();}
    public void holdFire(boolean held){queueEvent(()->{scene.fireHeld=held;if(held)scene.fire();});requestRender();}
    public void reload(){queueEvent(()->{if(scene.playing)scene.reloadWeapon();});requestRender();}
    public void toggleNpcs(){queueEvent(scene::toggleNpcs);requestRender();}
    public void exitPlay(){queueEvent(()->{scene.playing=false;scene.fireHeld=false;scene.npcs.disable();scene.aimHeld=false;if(scene.motion!=null)scene.motion.stop();});requestRender();}
    public void enterPlay(){queueEvent(()->{scene.playing=true;scene.combat.reset();scene.mapEvents.reset();scene.mapEvents.mapStart();scene.combatTick=0;scene.mode=2;scene.solid=scene.triangleCount>0;scene.follow=true;scene.zoom=850;if(scene.actor!=null&&!scene.actor.active())scene.toggleActor();scene.centerActor();});requestRender();}
    public void selectActor(boolean marine){queueEvent(()->scene.selectActor(marine));requestRender();}
    public void moveActor(float forward,float right){queueEvent(()->scene.moveActor(forward,right));requestRender();}
    public void followActor(boolean enabled){queueEvent(()->{scene.follow=enabled;if(enabled)scene.centerActor();});requestRender();}
    public void resetActor(){queueEvent(()->{if(scene.actorReady){scene.motion.reset();scene.combat.reset();scene.mapEvents.reset();if(scene.playing)scene.mapEvents.mapStart();scene.combatTick=0;scene.fireHeld=false;scene.npcs.disable();scene.centerActor();}});requestRender();}
    public void setQuality(int budget){queueEvent(()->scene.props.setBudget(budget));requestRender();}
    public void benchmark(){
        queueEvent(() -> scene.startBenchmark());requestRender();
    }
    public void toggleTexture() {
        queueEvent(() -> scene.textured=!scene.textured);
        requestRender();
    }
    public void zoom(float factor) {
        queueEvent(() -> scene.zoom=Math.max(120,Math.min(2400,scene.zoom*factor)));
        requestRender();
    }
    public void move(float forward, float right, float up) {
        queueEvent(() -> scene.move(forward,right,up));
        requestRender();
    }
    public void resetCamera() {
        queueEvent(() -> scene.resetCamera());
        requestRender();
    }
    @Override public boolean onTouchEvent(MotionEvent event) {
        if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
            getParent().requestDisallowInterceptTouchEvent(true);
            lastX = event.getX(); lastY = event.getY(); return true;
        }
        if (event.getActionMasked() == MotionEvent.ACTION_MOVE) {
            final float dx = event.getX() - lastX, dy = event.getY() - lastY;
            lastX = event.getX(); lastY = event.getY();
            queueEvent(() -> { if(scene.mode==1){scene.lookYaw -= dx*.25f; scene.lookPitch=Math.max(-85,Math.min(85,scene.lookPitch+dy*.25f));} else if(scene.mode==2){scene.lookYaw-=dx*.25f;} else {scene.yaw += dx*.4f; scene.pitch=Math.max(-85,Math.min(85,scene.pitch+dy*.4f));} });
            requestRender();
        }
        if(event.getActionMasked()==MotionEvent.ACTION_UP||event.getActionMasked()==MotionEvent.ACTION_CANCEL) getParent().requestDisallowInterceptTouchEvent(false);
        return true;
    }
    private static final class Scene implements Renderer {
        private final FloatBuffer vertices, triangleVertices, uvVertices;
        private final ByteBuffer atlasPixels,lightPixels;
        private final FloatBuffer lightVertices;
        private int lightTex,lightVbo,lightSampler,lightMode;
        private boolean originalLight=true;
        private final Runnable redraw;
        private int benchFrames;
        private long benchStart,benchNanos;
        private final long[] benchTimes=new long[120];
        private float savedYaw,savedLookYaw;
        private final int count, triangleCount;
        private int program, vao, vbo, faceVao, faceVbo, uvVbo, texture, mvp, solidUniform, atlasUniform, cutUniform, markerUniform, markerVao, markerVbo, textureMode;
        private boolean solid, collide=true, cut=true,textured=true;
        private int mode;
        private float scale,zoom=1200;
        private final java.util.List<float[]> points;
        private int pointIndex=0;
        private final float[] center=new float[3];
        private final BspCollision collision;
        private final InstancedProps props;
        private AnimatedActor actor;
        private final AnimatedActor drone,marine,npcModel;
        private final NpcPreview npcs;
        private final CombatPreview combat;
        private final MapEventRuntime mapEvents;
        private boolean playing,fireHeld;
        private volatile String hud="VIDA 100 | MUNIÇÃO 24/96";
        private long combatTick,traceEnd;
        private final float[] trace=new float[6];
        private final FloatBuffer traceBuffer=ByteBuffer.allocateDirect(24).order(ByteOrder.nativeOrder()).asFloatBuffer();
        private boolean aimHeld,npcMoving;
        private float aimYaw;
        private long npcTick;
        private final ActorMotion motion;
        private final FootstepAudio audio;
        private float footDistance;
        private boolean actorReady,follow=true;
        private long actorTick;
        private int instanceUniform;
        private final FloatBuffer marker=ByteBuffer.allocateDirect(12).order(ByteOrder.nativeOrder()).asFloatBuffer();
        private float lookYaw,lookPitch,camX,camY,camZ,step;
        private final float[] initial=new float[4];
        private final float[] model=new float[16],combined=new float[16];
        private float aspect=1;
        private float yaw = 30, pitch = -35;
        private final float[] projection = new float[16];
        Scene(float[] xyz, float[] triangles, float[] spawn, float[] uv, byte[] atlas, BspCollision collision,java.util.List<float[]> points,PropInstances instances,float[] lightUV,byte[] lightRGB,ActorPreview actorData,ActorPreview marineData,FootstepAudio audio,BspMetadata metadata,Runnable redraw) {
            this.redraw=redraw;this.audio=audio;
            this.collision=collision;this.points=points;
            count = xyz.length / 3;
            float[] min = {Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY};
            float[] max = {Float.NEGATIVE_INFINITY,Float.NEGATIVE_INFINITY,Float.NEGATIVE_INFINITY};
            for (int i = 0; i < xyz.length; i++) { int a = i % 3; min[a] = Math.min(min[a], xyz[i]); max[a] = Math.max(max[a], xyz[i]); }
            float extent = Math.max(1, Math.max(max[0]-min[0], Math.max(max[1]-min[1], max[2]-min[2])));
            scale=2f/extent;step=48*scale;
            for(int a=0;a<3;a++)center[a]=(min[a]+max[a])*.5f;
            props=new InstancedProps(instances,scale,center);
            drone=actorData==null?null:new AnimatedActor(actorData,scale);
            marine=marineData==null?null:new AnimatedActor(marineData,scale);
            actor=marine!=null?marine:drone;
            FloorSurface floor=new FloorSurface(triangles);
            motion=actor==null?null:new ActorMotion(floor,collision);
            npcModel=actorData==null?null:new AnimatedActor(actorData,scale);
            npcs=new NpcPreview(floor,collision,metadata.npcSpawns);combat=new CombatPreview(collision);mapEvents=new MapEventRuntime(metadata);
            if(spawn!=null) {
                for(int a=0;a<3;a++) initial[a]=(spawn[a]-(min[a]+max[a])*.5f)/extent*2;
                initial[3]=spawn[3];
            }
            if(collision!=null&&collision.occupied(initial[0]/scale+center[0],initial[1]/scale+center[1],initial[2]/scale+center[2],8)){
                // Try nearby vertical offsets without assuming a valid game spawn.
                float base=initial[2];
                for(int z=16;z<=128;z+=16){
                    float candidate=base+z*scale;
                    if(!collision.occupied(initial[0]/scale+center[0],initial[1]/scale+center[1],candidate/scale+center[2],8)){initial[2]=candidate;break;}
                }
            }
            resetCamera();
            for (int i = 0; i < xyz.length; i++) { int a = i % 3; xyz[i] = (xyz[i] - (min[a]+max[a])*.5f) / extent * 2; }
            vertices = ByteBuffer.allocateDirect(xyz.length * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            vertices.put(xyz).position(0);
            triangleCount = triangles.length / 3;
            for (int i=0; i<triangles.length; i++) {
                int a=i%3;
                triangles[i]=(triangles[i]-(min[a]+max[a])*.5f)/extent*2;
            }
            triangleVertices=ByteBuffer.allocateDirect(triangles.length*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            triangleVertices.put(triangles).position(0);
            solid=triangleCount>0;
            uvVertices=ByteBuffer.allocateDirect(uv.length*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            uvVertices.put(uv).position(0);
            atlasPixels=ByteBuffer.allocateDirect(atlas.length);atlasPixels.put(atlas).position(0);
            lightVertices=ByteBuffer.allocateDirect(lightUV.length*4).order(ByteOrder.nativeOrder()).asFloatBuffer();lightVertices.put(lightUV).position(0);
            lightPixels=ByteBuffer.allocateDirect(lightRGB.length);lightPixels.put(lightRGB).position(0);
        }
        void aim(float forward,float right){
            if(!actorReady||actor==null||!actor.active())return;
            aimHeld=Math.hypot(forward,right)>.12;
            if(aimHeld){
                aimYaw=lookYaw-(float)Math.toDegrees(Math.atan2(right,forward));
                motion.yaw=aimYaw;
            }
        }
        void reloadWeapon(){boolean was=combat.reloading();combat.requestReload();if(!was&&combat.reloading()&&audio!=null)audio.event("reload");}
        void fire(){
            if(!playing||!actorReady||actor!=marine||!actor.active())return;
            int before=combat.kills;
            float range=combat.shoot(motion,npcs.actors);if(range<0)return;
            if(audio!=null){audio.event("shot");if(combat.kills>before)audio.event("death");}
            double a=Math.toRadians(motion.yaw);
            trace[0]=(motion.x-center[0])*scale;trace[1]=(motion.y-center[1])*scale;trace[2]=(motion.z+32-center[2])*scale;
            trace[3]=trace[0]+(float)Math.cos(a)*range*scale;trace[4]=trace[1]+(float)Math.sin(a)*range*scale;trace[5]=trace[2];
            traceEnd=System.nanoTime()+100000000L;
            android.util.Log.i("AlienPortCombat",combat.hud(npcs.actors.size()));
        }
        void toggleNpcs(){
            if(npcs.enabled){npcs.disable();return;}
            if(!actorReady||actor!=marine||!actor.active()||npcModel==null)return;
            combat.startWave();
            int n=npcs.activate(motion.x,motion.y,motion.z,points);
            if(!npcModel.active())npcModel.toggle();
            npcTick=0;
            android.util.Log.i("AlienPortNPC","activated="+n+" authored="+npcs.authoredCount+" fallback="+(n-npcs.authoredCount)+" experimental");
        }
        void selectActor(boolean chooseMarine){
            AnimatedActor next=chooseMarine?marine:drone;
            if(next==null||next==actor)return;
            boolean active=actor!=null&&actor.active();
            if(active)actor.toggle();actor=next;
            if(active)actor.toggle();
            actorTick=0;footDistance=0;npcs.disable();aimHeld=false;
        }
        void toggleActor(){
            if(actor==null)return;
            if(actor.active()){actor.toggle();motion.stop();return;}
            if(!actorReady){
                actorReady=motion.spawn(camX/scale+center[0],camY/scale+center[1],camZ/scale+center[2],lookYaw);
                if(!actorReady)for(float[] p:points)if(motion.spawn(p[0],p[1],p[2],p[3])){actorReady=true;break;}
                if(!actorReady){android.util.Log.w("AlienPortMotion","No supported spawn floor");return;}
                android.util.Log.i("AlienPortMotion","spawn x="+motion.x+" y="+motion.y+" floor="+motion.z);
            }
            actor.toggle();actorTick=0;centerActor();
        }
        void centerActor(){
            if(!actorReady||!follow)return;
            camX=(motion.x-center[0])*scale;camY=(motion.y-center[1])*scale;camZ=(motion.z+48-center[2])*scale;
        }
        void moveActor(float forward,float right){
            if(actor==null||!actor.active()||mode!=2)return;
            motion.move(forward,right,lookYaw);actorTick=0;
        }
        void startBenchmark(){
            if(benchFrames>0)return;
            savedYaw=yaw;savedLookYaw=lookYaw;benchFrames=120;benchNanos=0;benchStart=System.nanoTime();
            android.util.Log.i("AlienPortBench","start mode="+mode+" frames=120");
        }
        void resetCamera(){
            camX=initial[0];camY=initial[1];camZ=initial[2];lookYaw=initial[3];lookPitch=0;
            yaw=30;pitch=-35;zoom=1200;pointIndex=0;
        }
        void nextPoint(){
            if(points.isEmpty())return;
            for(int n=0;n<points.size();n++){
                pointIndex=(pointIndex+1)%points.size();float[] p=points.get(pointIndex);
                if(collision!=null&&collision.occupied(p[0],p[1],p[2],8))continue;
                camX=(p[0]-center[0])*scale;camY=(p[1]-center[1])*scale;camZ=(p[2]-center[2])*scale;
                lookYaw=p[3];lookPitch=0;return;
            }
        }
        void move(float forward,float right,float up){
            if(mode==0)return;
            double a=Math.toRadians(lookYaw);
            float dx=(float)(Math.cos(a)*forward+Math.sin(a)*right)*48;
            float dy=(float)(Math.sin(a)*forward-Math.cos(a)*right)*48;
            float dz=up*48;
            if(collide&&collision!=null){
                float[] next=collision.move(camX/scale+center[0],camY/scale+center[1],camZ/scale+center[2],dx,dy,dz,8);
                camX=(next[0]-center[0])*scale;camY=(next[1]-center[1])*scale;camZ=(next[2]-center[2])*scale;
            }else{camX+=dx*scale;camY+=dy*scale;camZ+=dz*scale;}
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
            int vs = shader(GLES30.GL_VERTEX_SHADER, "#version 300 es\nlayout(location=0) in vec3 p; layout(location=1) in vec3 uvslot; layout(location=2) in vec3 axisX; layout(location=3) in vec3 axisY; layout(location=4) in vec3 axisZ; layout(location=5) in vec3 instanceOffset; layout(location=6) in vec3 lm; uniform int instanced; uniform mat4 m; out vec3 lmUV; out vec3 pos; out vec2 uv; flat out int slot; void main(){pos=instanced==1?axisX*p.x+axisY*p.y+axisZ*p.z+instanceOffset:p;lmUV=instanced==1?vec3(0.0):lm;uv=uvslot.xy;slot=int(floor(uvslot.z+.5));gl_Position=m*vec4(pos,1.0);gl_PointSize=14.0;}");
            int fs = shader(GLES30.GL_FRAGMENT_SHADER, "#version 300 es\nprecision highp float; in vec3 lmUV; in vec3 pos; in vec2 uv; flat in int slot; uniform int solid; uniform int textured; uniform float cut; uniform int marker; uniform sampler2D atlas; uniform sampler2D lightmap; uniform int originalLight; out vec4 c; void main(){if(marker==2){c=vec4(1.0,.82,.28,1.0);return;}if(marker==1){if(length(gl_PointCoord-vec2(.5))>.5)discard;c=vec4(1.0,.7,.15,1.0);return;}if(pos.z>cut)discard;if(solid==0){c=vec4(.25,.85,.72,1.0);return;} vec3 n=cross(dFdx(pos),dFdy(pos));float len=length(n);float l=len>0.00000001?abs(dot(n/len,normalize(vec3(.3,.5,1.0)))):0.0;vec3 base=slot<0?vec3(.68,.61,.52):vec3(.28,.64,.70);if(slot>0&&textured==1){vec2 tile=vec2(float(slot%32),float(slot/32));base=texture(atlas,(tile*64.0+vec2(.5)+fract(uv)*63.0)/2048.0).rgb;}vec3 illumination=vec3(.35+.65*l);if(originalLight==1&&lmUV.z>.5)illumination=texture(lightmap,lmUV.xy).rgb;c=vec4(base*illumination,1.0);}");
            program = GLES30.glCreateProgram();
            GLES30.glAttachShader(program,vs); GLES30.glAttachShader(program,fs); GLES30.glLinkProgram(program);
            int[] a = new int[1]; GLES30.glGetProgramiv(program,GLES30.GL_LINK_STATUS,a,0);
            if (a[0] == 0) throw new IllegalStateException(GLES30.glGetProgramInfoLog(program));
            GLES30.glDeleteShader(vs); GLES30.glDeleteShader(fs);
            mvp = GLES30.glGetUniformLocation(program,"m");
            instanceUniform=GLES30.glGetUniformLocation(program,"instanced");
            solidUniform=GLES30.glGetUniformLocation(program,"solid");
            atlasUniform=GLES30.glGetUniformLocation(program,"atlas");
            lightSampler=GLES30.glGetUniformLocation(program,"lightmap");lightMode=GLES30.glGetUniformLocation(program,"originalLight");
            textureMode=GLES30.glGetUniformLocation(program,"textured");
            cutUniform=GLES30.glGetUniformLocation(program,"cut");markerUniform=GLES30.glGetUniformLocation(program,"marker");
            GLES30.glGenTextures(1,a,0);texture=a[0];GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,texture);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            atlasPixels.position(0);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA, BspTextures.SIZE,BspTextures.SIZE,0,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,atlasPixels);
            GLES30.glGenTextures(1,a,0);lightTex=a[0];GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,lightTex);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            lightPixels.position(0);GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGB,BspLightmaps.SIZE,BspLightmaps.SIZE,0,GLES30.GL_RGB,GLES30.GL_UNSIGNED_BYTE,lightPixels);
            GLES30.glGenVertexArrays(1,a,0); vao=a[0]; GLES30.glBindVertexArray(vao);
            GLES30.glGenBuffers(1,a,0); vbo=a[0]; GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vbo);
            vertices.position(0);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,count*12,vertices,GLES30.GL_STATIC_DRAW);
            GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,12,0); GLES30.glEnableVertexAttribArray(0);
            GLES30.glGenVertexArrays(1,a,0);markerVao=a[0];GLES30.glBindVertexArray(markerVao);
            GLES30.glGenBuffers(1,a,0);markerVbo=a[0];GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,markerVbo);
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,24,null,GLES30.GL_DYNAMIC_DRAW);
            GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,12,0);GLES30.glEnableVertexAttribArray(0);
            if (triangleCount>0) {
                GLES30.glGenVertexArrays(1,a,0); faceVao=a[0]; GLES30.glBindVertexArray(faceVao);
                GLES30.glGenBuffers(1,a,0); faceVbo=a[0]; GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,faceVbo);
                triangleVertices.position(0);
                GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,triangleCount*12,triangleVertices,GLES30.GL_STATIC_DRAW);
                GLES30.glVertexAttribPointer(0,3,GLES30.GL_FLOAT,false,12,0); GLES30.glEnableVertexAttribArray(0);
                if(uvVertices.capacity()==triangleCount*3){
                    GLES30.glGenBuffers(1,a,0);uvVbo=a[0];GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,uvVbo);
                    uvVertices.position(0);
                    GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,triangleCount*12,uvVertices,GLES30.GL_STATIC_DRAW);
                    GLES30.glVertexAttribPointer(1,3,GLES30.GL_FLOAT,false,12,0);GLES30.glEnableVertexAttribArray(1);
                }
            }
            if(triangleCount>0&&lightVertices.capacity()==triangleCount*3){
                GLES30.glBindVertexArray(faceVao);GLES30.glGenBuffers(1,a,0);lightVbo=a[0];
                GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,lightVbo);lightVertices.position(0);
                GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,triangleCount*12,lightVertices,GLES30.GL_STATIC_DRAW);
                GLES30.glVertexAttribPointer(6,3,GLES30.GL_FLOAT,false,12,0);GLES30.glEnableVertexAttribArray(6);
            }
            props.prepare();if(drone!=null)drone.prepare();if(marine!=null)marine.prepare();if(npcModel!=null)npcModel.prepare();
        }
        @Override public void onSurfaceChanged(GL10 gl,int w,int h) {
            GLES30.glViewport(0,0,w,h); aspect=(float)Math.max(1,w)/Math.max(1,h);
        }
        @Override public void onDrawFrame(GL10 gl) {
            long frameStart=System.nanoTime();
            if(benchFrames>0){yaw+=.75f;lookYaw+=.75f;}
            boolean actorMoving=false;
            if(mode==2&&solid&&actor!=null&&actor.active()&&actorReady){
                actorMoving=motion.moving();
                if(actorMoving){
                    float dt=actorTick==0?1f/60:(frameStart-actorTick)*1e-9f;
                    float x=motion.x,y=motion.y;motion.update(dt,collide);centerActor();
                    if(motion.grounded){footDistance+=(float)Math.hypot(motion.x-x,motion.y-y);if(footDistance>=48){footDistance%=48;if(audio!=null)audio.step(actor==marine);}}
                    else footDistance=0;
                }
                actorTick=frameStart;
                if(actorMoving&&!motion.moving())android.util.Log.i("AlienPortMotion","stopped x="+motion.x+" y="+motion.y+" floor="+motion.z+" grounded="+motion.grounded);
            }else actorTick=0;
            npcMoving=false;
            if(mode==2&&solid&&actorReady&&actor==marine&&actor.active()&&npcs.enabled){
                float dt=npcTick==0?1f/60:(frameStart-npcTick)*1e-9f;npcTick=frameStart;
                npcMoving=npcs.update(dt,motion);
            }else npcTick=0;
            if(playing&&actorReady&&actor==marine&&actor.active()){
                float dt=combatTick==0?1f/60:(frameStart-combatTick)*1e-9f;combatTick=frameStart;
                if(combat.life>0)mapEvents.updateTouches(motion.x,motion.y,motion.z);
                if(mapEvents.tick(dt))redraw.run();
                int previousLife=combat.life;
                if(combat.tick(dt,motion,npcs.actors))redraw.run();
                if(combat.life<previousLife&&audio!=null)audio.event("attack");
                if(fireHeld&&combat.life>0){if(combat.ammo==0)reloadWeapon();else fire();if(combat.ammo>0||combat.reserve>0||combat.reloading())redraw.run();}
                if(combat.life<=0)motion.stop();
                hud=combat.hud(npcs.actors.size())+" | "+mapEvents.summary();
            }else combatTick=0;
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
            if(mode==2){
                float span=zoom*scale*.5f;
                Matrix.orthoM(projection,0,-span*aspect,span*aspect,-span,span,.001f,20);
                double a=Math.toRadians(lookYaw);
                float dist=zoom*scale;
                Matrix.setLookAtM(model,0,camX-(float)Math.cos(a)*dist*.6f,camY-(float)Math.sin(a)*dist*.6f,camZ+dist,
                    camX,camY,camZ-24*scale,0,0,1);
            }else if(mode==1){
                Matrix.perspectiveM(projection,0,70,aspect,Math.max(.00001f,step/48),20);
                double a=Math.toRadians(lookYaw), p=Math.toRadians(lookPitch);
                float dx=(float)(Math.cos(a)*Math.cos(p)),dy=(float)(Math.sin(a)*Math.cos(p)),dz=(float)Math.sin(p);
                Matrix.setLookAtM(model,0,camX,camY,camZ,camX+dx,camY+dy,camZ+dz,0,0,1);
            }else{
                Matrix.perspectiveM(projection,0,50,aspect,.1f,20);
                Matrix.setIdentityM(model,0);Matrix.translateM(model,0,0,0,-4);
                Matrix.rotateM(model,0,pitch,1,0,0);Matrix.rotateM(model,0,yaw,0,0,1);
            }
            Matrix.multiplyMM(combined,0,projection,0,model,0);
            GLES30.glUseProgram(program); GLES30.glUniformMatrix4fv(mvp,1,false,combined,0);
            GLES30.glUniform1i(solidUniform,solid?1:0);
            GLES30.glUniform1i(instanceUniform,0);
            GLES30.glUniform1i(textureMode,textured?1:0);
            GLES30.glUniform1f(cutUniform,mode==2&&cut?camZ+64*scale:Float.MAX_VALUE);
            GLES30.glUniform1i(markerUniform,0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,texture);GLES30.glUniform1i(atlasUniform,0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE1);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,lightTex);GLES30.glUniform1i(lightSampler,1);GLES30.glUniform1i(lightMode,originalLight?1:0);
            GLES30.glBindVertexArray(solid?faceVao:vao);
            GLES30.glDrawArrays(solid?GLES30.GL_TRIANGLES:GLES30.GL_LINES,0,solid?triangleCount:count);
            if(solid){
                GLES30.glUniform1i(instanceUniform,1);
                props.draw(mode,camX,camY,camZ,zoom,aspect,cut,combined);
                GLES30.glUniform1i(instanceUniform,0);
            }
            if(solid&&mode==2&&actor!=null&&actor.active()){
                GLES30.glUniform1f(cutUniform,Float.MAX_VALUE);
                GLES30.glUniform1i(instanceUniform,1);
                actor.draw((motion.x-center[0])*scale,(motion.y-center[1])*scale,(motion.z-center[2])*scale,motion.yaw,motion.moving()||benchFrames>0);
                GLES30.glUniform1i(instanceUniform,0);
                if(benchFrames==0&&(motion.moving()||actor.transitioning()))redraw.run();
            }
            if(solid&&mode==2&&npcs.enabled&&npcModel!=null){
                GLES30.glUniform1f(cutUniform,Float.MAX_VALUE);GLES30.glUniform1i(instanceUniform,1);
                for(ActorMotion npc:npcs.actors)npcModel.draw((npc.x-center[0])*scale,(npc.y-center[1])*scale,(npc.z-center[2])*scale,npc.yaw,npcMoving);
                GLES30.glUniform1i(instanceUniform,0);
                if(npcMoving||npcModel.transitioning())redraw.run();
            }
            if(playing&&frameStart<traceEnd){
                traceBuffer.clear();traceBuffer.put(trace).flip();GLES30.glBindVertexArray(markerVao);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,markerVbo);
                GLES30.glBufferSubData(GLES30.GL_ARRAY_BUFFER,0,24,traceBuffer);GLES30.glUniform1i(markerUniform,2);GLES30.glDrawArrays(GLES30.GL_LINES,0,2);GLES30.glUniform1i(markerUniform,0);redraw.run();
            }
            if(mode==2&&(actor==null||!actor.active())){
                marker.clear();marker.put(camX).put(camY).put(camZ);marker.flip();
                GLES30.glBindVertexArray(markerVao);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,markerVbo);
                GLES30.glBufferSubData(GLES30.GL_ARRAY_BUFFER,0,12,marker);
                GLES30.glUniform1i(markerUniform,1);
                GLES30.glDisable(GLES30.GL_DEPTH_TEST);GLES30.glDrawArrays(GLES30.GL_POINTS,0,1);GLES30.glEnable(GLES30.GL_DEPTH_TEST);
            }
            if(benchFrames>0){
                GLES30.glFinish();long ns=System.nanoTime()-frameStart;
                benchTimes[120-benchFrames]=ns;benchNanos+=ns;
                if(--benchFrames==0){
                    long elapsed=System.nanoTime()-benchStart;
                    java.util.Arrays.sort(benchTimes);
                    android.util.Log.i("AlienPortBench",String.format(java.util.Locale.ROOT,"done mode=%d frames=120 elapsed_ms=%.2f fps=%.2f sync_mean_ms=%.2f sync_p95_ms=%.2f",mode,elapsed/1e6,120e9/elapsed,benchNanos/120e6,benchTimes[113]/1e6));
                    yaw=savedYaw;lookYaw=savedLookYaw;
                }
                redraw.run();
            }
        }
    }
}
