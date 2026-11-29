package br.guimax.alienport;
import java.nio.*;

public class BspCollisionTest {
    static void check(boolean ok){if(!ok)throw new AssertionError();}
    static void lump(ByteBuffer b,int id,int off,int size){b.putInt(8+id*16,off);b.putInt(12+id*16,size);}
    public static void main(String[] args)throws Exception{
        ByteBuffer b=ByteBuffer.allocate(1036+120+48+32+2+12+48).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(0,0x50534256);b.putInt(4,20);
        int p=1036;
        lump(b,1,p,120);
        for(int i=0;i<6;i++){b.putFloat(p+i*20+(i/2)*4,i%2==0?1:-1);b.putFloat(p+i*20+12,i%2==0?10:0);}
        p+=120;lump(b,14,p,48);b.putInt(p+36,-1);p+=48;
        lump(b,10,p,32);b.putInt(8+10*16+8,1);b.putShort(p+26,(short)1);p+=32;
        lump(b,17,p,2);p+=2;lump(b,18,p,12);b.putInt(p+4,6);b.putInt(p+8,1);p+=12;
        lump(b,19,p,48);for(int i=0;i<6;i++)b.putShort(p+i*8,(short)i);
        BspCollision c=BspCollision.read(b.array());
        check(c.count==1&&c.occupied(5,5,5,0)&&!c.occupied(-10,5,5,0));
        float hit=c.fraction(-10,5,5,20,0,0,1);
        check(hit>.4f&&hit<.45f);
        check(c.fraction(-10,20,5,20,0,0,1)==1);
        check(c.fraction(5,5,5,-20,0,0,1)==1);
        check(c.fraction(5,5,5,1,0,0,1)==0);
        float[] moved=c.move(-10,5,5,20,5,0,1);
        check(moved[0]<-1&&moved[1]==10);
        FloorSurface floor=new FloorSurface(new float[]{-200,-100,-27,200,-100,-27,200,100,-27,-200,-100,-27,200,100,-27,-200,100,-27});
        ActorMotion player=new ActorMotion(floor,null),enemy=new ActorMotion(floor,null);
        check(player.spawn(-80,5,21,0)&&enemy.spawn(90,5,21,0));
        java.util.List<ActorMotion> enemies=new java.util.ArrayList<>();enemies.add(enemy);
        CombatPreview combat=new CombatPreview(c);
        for(int shot=0;shot<3;shot++){
            float range=combat.shoot(player,enemies);check(range>79&&range<81);
            for(int tick=0;tick<4;tick++)combat.tick(.05f,player,enemies);
        }
        check(enemies.size()==1&&combat.kills==0&&combat.ammo==21);
        System.out.println("BSP world brush collision and virtual shot obstruction fixtures passed");
    }
}
