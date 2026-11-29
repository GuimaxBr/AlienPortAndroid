package br.guimax.alienport;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.io.*;
import java.security.*;
import java.util.*;

final class ActorPreview {
    final int triangles,frames;
    final boolean idle;
    final float fps;
    final String clip;
    final float[] uv,xyz;
    private ActorPreview(int triangles,int frames,float fps,String clip,float[] uv,float[] xyz,boolean idle){
        this.triangles=triangles;this.frames=frames;this.fps=fps;this.clip=clip;this.uv=uv;this.xyz=xyz;this.idle=idle;
    }
    static ActorPreview read(byte[] asset,byte[] map,BspTextures textures)throws IOException{
        if(asset.length<54||asset.length>10*1024*1024)throw new IOException("Actor preview size");
        ByteBuffer b=ByteBuffer.wrap(asset).order(ByteOrder.LITTLE_ENDIAN);
        int magic=b.getInt(),triangles=b.getInt(),frames=b.getInt();float fps=b.getFloat();
        boolean idle=magic==0x32415041;
        if((magic!=0x31415041&&!idle)||triangles<1||triangles>20000||frames<2||frames>24||!Float.isFinite(fps)||fps<.1||fps>120)throw new IOException("Actor bounds");
        byte[] expected=new byte[32];b.get(expected);
        try{if(!Arrays.equals(expected,MessageDigest.getInstance("SHA-256").digest(map)))throw new IOException("Actor map mismatch");}
        catch(NoSuchAlgorithmException e){throw new IOException(e);}
        int materials=b.getInt(),len=Short.toUnsignedInt(b.getShort());
        if(materials<0||materials>256||len>512||len>b.remaining())throw new IOException("Actor material table");
        byte[] label=new byte[len];b.get(label);
        int[] slots=new int[materials+1];slots[0]=-1;
        for(int i=1;i<=materials;i++){
            if(b.remaining()<2)throw new IOException("Actor material name");
            int n=Short.toUnsignedInt(b.getShort());
            if(n<1||n>1024||n>b.remaining())throw new IOException("Actor material bounds");
            byte[] raw=new byte[n];b.get(raw);
            int slot=textures==null?0:textures.slotName(new String(raw,StandardCharsets.UTF_8));slots[i]=slot>0?slot:-1;
        }
        int count=triangles*9;
        if(b.remaining()!=(long)count*4*(frames+1+(idle?1:0)))throw new IOException("Actor asset length");
        float[] uv=new float[count],xyz=new float[count*(frames+(idle?1:0))];
        for(int i=0;i<count;i+=3){
            float u=b.getFloat(),v=b.getFloat(),id=b.getFloat();
            if(!Float.isFinite(u)||!Float.isFinite(v)||!Float.isFinite(id)||id!=(int)id||id<0||id>=slots.length)throw new IOException("Actor UV");
            uv[i]=u;uv[i+1]=v;uv[i+2]=slots[(int)id];
        }
        for(int i=0;i<xyz.length;i++){xyz[i]=b.getFloat();if(!Float.isFinite(xyz[i])||Math.abs(xyz[i])>100000)throw new IOException("Actor vertex");}
        return new ActorPreview(triangles,frames,fps,new String(label,StandardCharsets.UTF_8),uv,xyz,idle);
    }
}
