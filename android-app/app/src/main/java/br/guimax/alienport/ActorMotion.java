package br.guimax.alienport;

/** Independent diagnostic actor position, bounded ground movement and gravity. */
final class ActorMotion {
    private final FloorSurface floor;
    private final BspCollision brushes;
    float x,y,z,yaw;
    private float homeX,homeY,homeZ,homeYaw,remaining,dx,dy,fall;
    private float analog;
    private boolean held;
    boolean grounded;
    ActorMotion(FloorSurface floor,BspCollision brushes){this.floor=floor;this.brushes=brushes;}
    boolean spawn(float x,float y,float eye,float yaw){
        float h=floor.height(x,y,eye-192,eye+8);
        if(!Float.isFinite(h))return false;
        if(brushes!=null&&brushes.occupied(x,y,h+24,10))return false;
        homeX=x;homeY=y;homeZ=h;homeYaw=yaw;reset();return true;
    }
    void reset(){x=homeX;y=homeY;z=homeZ;yaw=homeYaw;remaining=fall=analog=0;held=false;grounded=true;}
    void stop(){remaining=analog=0;held=false;}
    void steer(float forward,float right,float viewYaw){
        if(!Float.isFinite(forward)||!Float.isFinite(right)){stop();return;}
        float len=(float)Math.hypot(forward,right);
        remaining=0;analog=Math.min(1,len);held=analog>.12f;
        if(!held){analog=0;return;}
        double a=Math.toRadians(viewYaw);
        dx=(float)(Math.cos(a)*forward+Math.sin(a)*right)/len;
        dy=(float)(Math.sin(a)*forward-Math.cos(a)*right)/len;
        yaw=(float)Math.toDegrees(Math.atan2(dy,dx));
    }
    void move(float forward,float right,float viewYaw){
        double a=Math.toRadians(viewYaw);
        float nx=(float)(Math.cos(a)*forward+Math.sin(a)*right);
        float ny=(float)(Math.sin(a)*forward-Math.cos(a)*right);
        float len=(float)Math.hypot(nx,ny);
        if(len<.01f)return;
        held=false;analog=0;
        nx/=len;ny/=len;
        remaining=nx*dx+ny*dy>.98f?Math.min(240,remaining+96):96;
        dx=nx;dy=ny;yaw=(float)Math.toDegrees(Math.atan2(dy,dx));
    }
    boolean moving(){return held||remaining>.01f||!grounded;}
    void update(float seconds,boolean collide){
        float dt=Math.max(0,Math.min(.05f,seconds));
        float distance=held?160*analog*dt:Math.min(remaining,160*dt);
        if(distance>0){
            float nx=x+dx*distance,ny=y+dy*distance;
            float support=floor.height(nx,ny,z-256,z+18);
            if(collide&&brushes!=null){
                float lift=Float.isFinite(support)?Math.max(z,support)-z:0;
                float[] p=brushes.move(x,y,z+24+lift,dx*distance,dy*distance,0,10);
                nx=p[0];ny=p[1];
                support=floor.height(nx,ny,z-256,z+18);
            }
            // Reject entry into an unsupported region rather than falling outside the map.
            if(!Float.isFinite(support)){remaining=0;return;}
            if(Math.hypot(nx-x,ny-y)<distance*.02){remaining=0;}
            else if(!held)remaining-=distance;
            x=nx;y=ny;
            if(support>z&&grounded){z=support;fall=0;}
        }
        float h=floor.height(x,y,z-256,z+(grounded?18:.25f));
        if(Float.isFinite(h)&&z-h<=1){z=h;grounded=true;fall=0;}
        else{
            grounded=false;fall=Math.min(500,fall+800*dt);
            float next=z-fall*dt;
            if(Float.isFinite(h)&&next<=h){z=h;fall=0;grounded=true;}
            else z=next;
            if(z<homeZ-4096)reset();
        }
    }
}
