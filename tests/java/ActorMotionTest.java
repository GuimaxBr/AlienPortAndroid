package br.guimax.alienport;
public class ActorMotionTest {
    static void check(boolean ok){if(!ok)throw new AssertionError();}
    static void rect(float[] a,int i,float x0,float x1,float z){
        float[] t={x0,-100,z,x1,-100,z,x1,100,z,x0,-100,z,x1,100,z,x0,100,z};
        System.arraycopy(t,0,a,i,18);
    }
    public static void main(String[] args){
        float[] xyz=new float[54];
        rect(xyz,0,-100,100,0);rect(xyz,18,100,200,-30);rect(xyz,36,-100,100,200);
        FloorSurface floor=new FloorSurface(xyz);
        check(floor.count==6&&floor.height(0,0,-10,50)==0&&floor.height(0,0,-10,250)==200);
        check(floor.height(500,0,-100,100)==Float.NEGATIVE_INFINITY);
        ActorMotion m=new ActorMotion(floor,null);
        check(m.spawn(0,0,48,0)&&m.grounded);
        m.move(1,0,0);
        for(int i=0;i<60;i++)m.update(1f/60,true);
        check(Math.abs(m.x-96)<.02&&m.z==0&&!m.moving());
        m.move(1,0,0);
        for(int i=0;i<90;i++)m.update(1f/60,true);
        check(Math.abs(m.x-192)<.02&&m.z==-30&&m.grounded);
        m.move(1,0,0);
        for(int i=0;i<90;i++)m.update(1f/60,true);
        if(m.x>200.03f||m.moving())throw new AssertionError("edge x="+m.x+" moving="+m.moving());
        m.reset();check(m.x==0&&m.z==0&&m.grounded);
        check(!m.spawn(500,0,48,0));
        m.reset();m.steer(.5f,0,0);
        for(int i=0;i<60;i++)m.update(1f/60,true);
        check(Math.abs(m.x-80)<.05&&m.moving());
        m.steer(0,0,0);check(!m.moving());
        m.update(.05f,true);check(Math.abs(m.x-80)<.05);
        System.out.println("Actor motion and floor fixtures passed");
    }
}
