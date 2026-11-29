package br.guimax.alienport;
import java.nio.*;
import java.security.*;
import java.io.IOException;

public class PropPreviewTest {
    static void check(boolean ok){if(!ok)throw new AssertionError();}
    public static void main(String[] args)throws Exception{
        byte[] map={1,2,3};
        ByteBuffer b=ByteBuffer.allocate(44+4+2+4+72).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(0x324d5041).putInt(1).putInt(1).put(MessageDigest.getInstance("SHA-256").digest(map));
        b.putInt(1).putShort((short)4).put(new byte[]{'t','e','s','t'});
        for(float v:new float[]{0,0,0,1,0,0,0,1,0})b.putFloat(v);
        for(int i=0;i<3;i++)b.putFloat(0).putFloat(0).putFloat(1);
        PropPreview p=PropPreview.read(b.array(),map,null);
        check(p.instances==1&&p.xyz.length==9&&p.uv[2]==-1);
        SourceFiles.Mesh m=p.combine(new SourceFiles.Mesh(new float[9],new float[9]));
        check(m.xyz.length==18&&m.uv.length==18&&m.uv[11]==-1);
        try{PropPreview.read(b.array(),new byte[1],null);throw new AssertionError("Wrong map accepted");}catch(IOException expected){}
        System.out.println("Prop preview fixtures passed");
    }
}
