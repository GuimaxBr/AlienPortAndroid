package br.guimax.alienport;
import java.nio.*;
public class BspLightmapsTest {
    static void check(boolean ok){if(!ok)throw new AssertionError();}
    public static void main(String[] args)throws Exception{
        ByteBuffer data=ByteBuffer.allocate(1052).order(ByteOrder.LITTLE_ENDIAN);
        data.putInt(8+8*16,1036);data.putInt(12+8*16,16);
        for(int i=0;i<4;i++)data.put(1036+4*i,(byte)255);
        BspLightmaps lm=BspLightmaps.read(data.array());
        ByteBuffer face=ByteBuffer.allocate(56).order(ByteOrder.LITTLE_ENDIAN);
        face.putInt(36,1);face.putInt(40,1);
        BspLightmaps.Tile t=lm.face(face,0,0);
        check(t!=null&&lm.mapped==1&&(lm.rgb[0]&255)==255);
        check(BspLightmaps.decode(0,127)==0&&BspLightmaps.decode(255,-1)>180);
        ByteBuffer tex=ByteBuffer.allocate(72).order(ByteOrder.LITTLE_ENDIAN);
        tex.putFloat(32,1);tex.putFloat(52,1);
        float[] uv=new float[3];t.uv(new float[]{1,1,0},0,tex,0,uv);
        check(uv[0]==1.5f/BspLightmaps.SIZE&&uv[1]==1.5f/BspLightmaps.SIZE&&uv[2]==1);
        face.putInt(20,100);check(lm.face(face,0,0)==null&&lm.missing==1);
        ByteBuffer hdr=ByteBuffer.allocate(1036+56+16).order(ByteOrder.LITTLE_ENDIAN);
        hdr.putInt(8+58*16,1036);hdr.putInt(12+58*16,56);
        hdr.putInt(8+53*16,1092);hdr.putInt(12+53*16,16);
        hdr.putInt(1036+36,1);hdr.putInt(1036+40,1);
        hdr.put(1092,(byte)128);
        face.putInt(20,-1);
        BspLightmaps alternate=BspLightmaps.read(hdr.array());
        check(alternate.face(face,0,0)!=null&&alternate.hdrMapped==1);
        face.putInt(4,5);check(alternate.face(face,0,0)==null);
        ViewFrustum f=new ViewFrustum();f.update(new float[]{1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1});
        check(f.intersects(0,0,0,0)&&!f.intersects(2,0,0,.1f)&&f.intersects(1.1f,0,0,.2f));
        ByteBuffer di=ByteBuffer.allocate(176).order(ByteOrder.LITTLE_ENDIAN);
        ByteBuffer dv=ByteBuffer.allocate(25*20).order(ByteOrder.LITTLE_ENDIAN);
        ByteBuffer dt=ByteBuffer.allocate(32*2).order(ByteOrder.LITTLE_ENDIAN);
        di.putInt(20,2);di.putShort(36,(short)3);
        dv.putFloat(12*20+8,1);dv.putFloat(12*20+12,7);
        dt.putShort(0,(short)32);
        SourceFiles.DispGrid grid=SourceFiles.displacement(new float[]{0,0,0,0,40,0,40,40,0,40,0,0},di,dv,dt,0,3);
        check(grid.triangles.length==93&&grid.xyz[36]==20&&grid.xyz[37]==20&&grid.xyz[38]==7&&grid.flat[38]==0);
        try{SourceFiles.displacement(new float[12],di,dv,dt,0,4);throw new AssertionError("wrong face");}catch(java.io.IOException expected){}
        System.out.println("Lightmap, frustum and displacement fixtures passed");
    }
}
