package br.guimax.alienport;
import java.nio.*;
import java.security.MessageDigest;
public final class PropInstancesTest {
    public static void main(String[] args)throws Exception{
        byte[] map={1,2,3};
        ByteBuffer b=ByteBuffer.allocate(180).order(ByteOrder.LITTLE_ENDIAN);
        b.put(new byte[]{65,80,77,51}).putInt(1).putInt(2);
        b.put(MessageDigest.getInstance("SHA-256").digest(map)).putInt(0);
        b.putInt(1);
        for(float f:new float[]{0,0,0,10,0,0,0,10,0})b.putFloat(f);
        for(int i=0;i<9;i++)b.putFloat(0);
        for(int j=0;j<2;j++){
            b.putInt(0);
            for(float f:new float[]{100+j,200,300,0,90,0})b.putFloat(f);
        }
        PropInstances a=PropInstances.read(b.array(),map,null);
        if(a.models.size()!=1||a.instances!=2||a.uniqueTriangles!=1||a.potentialTriangles!=2)throw new AssertionError("counts");
        float[] m=a.models.get(0).placements.get(0).matrix;
        if(Math.abs(m[0])>.001||Math.abs(m[1]-1)>.001||m[9]!=100)throw new AssertionError("matrix");
        try{PropInstances.read(b.array(),new byte[]{0},null);throw new AssertionError("hash");}
        catch(java.io.IOException expected){}
        if(!a.byEntity.isEmpty())throw new AssertionError("legacy IDs");
        ByteBuffer linked=ByteBuffer.allocate(188).order(ByteOrder.LITTLE_ENDIAN);
        linked.put(b.array(),0,124);linked.putInt(0,0x344d5041);
        linked.put(b.array(),124,28).putInt(17);
        linked.put(b.array(),152,28).putInt(18);
        PropInstances v4=PropInstances.read(linked.array(),map,null);
        if(v4.byEntity.size()!=2||v4.byEntity.get(17).baseOrigin[0]!=100||v4.byEntity.get(18).baseOrigin[0]!=101)throw new AssertionError("entity mapping");
        linked.putInt(184,17);
        try{PropInstances.read(linked.array(),map,null);throw new AssertionError("duplicate entity");}
        catch(java.io.IOException expected){}
        System.out.println("PropInstances APM3/APM4 entity mapping OK");
    }
}
