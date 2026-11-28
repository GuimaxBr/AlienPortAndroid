import br.guimax.alienport.SourceFiles;
import java.nio.*;
import java.io.*;
public class SourceFilesTest {
    static ByteBuffer le(int size) { return ByteBuffer.allocate(size).order(ByteOrder.LITTLE_ENDIAN); }
    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    public static void main(String[] args) throws Exception {
        ByteBuffer b=le(1064);
        b.putInt(0,0x50534256); b.putInt(4,20);
        b.putInt(8+3*16,1036); b.putInt(12+3*16,24);
        b.putInt(8+12*16,1060); b.putInt(12+12*16,4);
        b.putFloat(1048,10); b.putShort(1062,(short)1);
        float[] e=SourceFiles.bspEdges(b.array());
        check(e.length==6 && e[3]==10);
        b.putShort(1062,(short)2);
        try { SourceFiles.bspEdges(b.array()); throw new AssertionError("invalid index accepted"); } catch(IOException expected) {}
        ByteBuffer tree=le(128);
        tree.put(new byte[]{'t','x','t',0,' ',0,'a',0});
        tree.putInt(0).putShort((short)0).putShort((short)0).putInt(0).putInt(1).putShort((short)-1);
        tree.put(new byte[]{0,0,0});
        int n=tree.position();
        ByteBuffer v=le(12+n); v.putInt(0x55aa1234).putInt(1).putInt(n).put(tree.array(),0,n);
        check(SourceFiles.vpkIndex(v.array()).contains("a.txt"));
        try { SourceFiles.vpkIndex(new byte[5]); throw new AssertionError("invalid VPK accepted"); } catch(IOException expected) {}
        System.out.println("BSP/VPK synthetic fixtures passed");
    }
}
