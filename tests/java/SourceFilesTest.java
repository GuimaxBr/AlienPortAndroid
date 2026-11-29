import br.guimax.alienport.SourceFiles;
import java.nio.*;
import java.io.*;
public class SourceFilesTest {
    static ByteBuffer le(int size) { return ByteBuffer.allocate(size).order(ByteOrder.LITTLE_ENDIAN); }
    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    static void lump(ByteBuffer b,int index,int offset,int size) {
        b.putInt(8+index*16,offset);
        b.putInt(12+index*16,size);
    }
    static void testFaces() throws Exception {
        // World quad with one reversed surfedge and one positive edge index.
        ByteBuffer b=le(1280);
        lump(b,3,1036,48); lump(b,12,1084,16);
        lump(b,13,1100,16); lump(b,7,1116,56);
        lump(b,14,1172,48); lump(b,6,1220,60);
        // Texinfo is 72 bytes, extend fixture to fit it.
        ByteBuffer full=le(1292); full.put(b.array()); b=full;
        lump(b,6,1220,72);
        b.putInt(0,0x50534256); b.putInt(4,20);
        b.putFloat(1048,10); b.putFloat(1060,10);
        b.putFloat(1064,10); b.putFloat(1076,10);
        b.putShort(1084,(short)0).putShort(1086,(short)1);
        b.putShort(1088,(short)2).putShort(1090,(short)1);
        b.putShort(1092,(short)2).putShort(1094,(short)3);
        b.putShort(1096,(short)3).putShort(1098,(short)0);
        b.putInt(1100,0).putInt(1104,-1).putInt(1108,2).putInt(1112,3);
        b.putShort(1124,(short)4); b.putShort(1128,(short)-1);
        b.putInt(1216,1);
        float[] t=SourceFiles.bspTriangles(b.array());
        check(t.length==18 && t[3]==10 && t[7]==10 && t[16]==10);
        b.putInt(1104,Integer.MIN_VALUE);
        try { SourceFiles.bspTriangles(b.array()); throw new AssertionError("bad surfedge accepted"); } catch(IOException expected) {}
        b.putInt(1104,-1);
        b.putInt(1284,0x80);
        try { SourceFiles.bspTriangles(b.array()); throw new AssertionError("nodraw face accepted"); } catch(IOException expected) {}
    }
    public static void main(String[] args) throws Exception {
        testFaces();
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
