package br.guimax.alienport;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.io.*;
import java.security.*;
import java.util.*;

final class PropPreview {
    final int instances;
    final float[] xyz,uv;
    private PropPreview(int instances,float[] xyz,float[] uv){this.instances=instances;this.xyz=xyz;this.uv=uv;}
    static PropPreview empty(){return new PropPreview(0,new float[0],new float[0]);}
    static PropPreview read(byte[] asset,byte[] map,BspTextures textures)throws IOException{
        if(asset.length<44)throw new IOException("Prop preview header");
        ByteBuffer b=ByteBuffer.wrap(asset).order(ByteOrder.LITTLE_ENDIAN);
        int magic=b.getInt(),n=b.getInt(),count=b.getInt();
        boolean textured=magic==0x324d5041;
        if((magic!=0x314d5041&&!textured)||n<1||n>1024||count<1||count>100000)
            throw new IOException("Prop preview bounds");
        byte[] expected=new byte[32];b.get(expected);
        try{
            if(!Arrays.equals(expected,MessageDigest.getInstance("SHA-256").digest(map)))throw new IOException("Prop preview map mismatch");
        }catch(NoSuchAlgorithmException e){throw new IOException(e);}
        int[] slots=new int[]{-1};
        if(textured){
            if(b.remaining()<4)throw new IOException("Prop material table");
            int materials=b.getInt();
            if(materials<0||materials>768)throw new IOException("Prop material count");
            slots=new int[materials+1];slots[0]=-1;
            for(int i=1;i<=materials;i++){
                if(b.remaining()<2)throw new IOException("Prop material name");
                int length=Short.toUnsignedInt(b.getShort());
                if(length<1||length>1024||length>b.remaining())throw new IOException("Prop material name bounds");
                byte[] raw=new byte[length];b.get(raw);
                String name=new String(raw,StandardCharsets.UTF_8);
                int slot=textures==null?0:textures.slotName(name);slots[i]=slot>0?slot:-1;
            }
        }
        if(b.remaining()!=count*36L*(textured?2:1))throw new IOException("Prop preview length");
        float[] xyz=new float[count*9],uv=new float[count*9];
        for(int i=0;i<xyz.length;i++){
            xyz[i]=b.getFloat();
            if(!Float.isFinite(xyz[i])||Math.abs(xyz[i])>1e7f)throw new IOException("Prop preview coordinates");
        }
        for(int i=0;i<uv.length;i+=3){
            if(textured){
                float u=b.getFloat(),v=b.getFloat(),id=b.getFloat();
                if(!Float.isFinite(u)||!Float.isFinite(v)||!Float.isFinite(id)||id!=(int)id||id<0||id>=slots.length)
                    throw new IOException("Prop UV");
                uv[i]=u;uv[i+1]=v;uv[i+2]=slots[(int)id];
            }else uv[i+2]=-1;
        }
        return new PropPreview(n,xyz,uv);
    }
    SourceFiles.Mesh combine(SourceFiles.Mesh world){
        if(xyz.length==0||world.xyz.length==0)return world;
        float[] all=Arrays.copyOf(world.xyz,world.xyz.length+xyz.length);
        System.arraycopy(xyz,0,all,world.xyz.length,xyz.length);
        float[] combinedUV=Arrays.copyOf(world.uv,all.length);
        System.arraycopy(uv,0,combinedUV,world.xyz.length,uv.length);
        return new SourceFiles.Mesh(all,combinedUV,Arrays.copyOf(world.lightUV,all.length));
    }
}
