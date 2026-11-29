package br.guimax.alienport;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.io.*;
import java.util.*;

final class PropInstances {
    static final class Model {
        final float[] xyz,uv;
        final float radius;
        final List<Placement> placements=new ArrayList<>();
        Model(float[] xyz,float[] uv){
            this.xyz=xyz;this.uv=uv;
            float r=0;
            for(int i=0;i<xyz.length;i+=3)r=Math.max(r,xyz[i]*xyz[i]+xyz[i+1]*xyz[i+1]+xyz[i+2]*xyz[i+2]);
            radius=(float)Math.sqrt(r);
        }
        int triangles(){return xyz.length/9;}
    }
    static final class Placement {
        final Model model;
        final float[] matrix=new float[12]; // 3 axes, then translation
        final int entityId;
        final float[] baseOrigin;
        float distance;
        Placement(Model model,float[] pose,int entityId){
            this.model=model;this.entityId=entityId;this.baseOrigin=Arrays.copyOf(pose,3);
            double p=Math.toRadians(pose[3]),y=Math.toRadians(pose[4]),r=Math.toRadians(pose[5]);
            float sp=(float)Math.sin(p),cp=(float)Math.cos(p),sy=(float)Math.sin(y),cy=(float)Math.cos(y),sr=(float)Math.sin(r),cr=(float)Math.cos(r);
            matrix[0]=cp*cy;matrix[1]=cp*sy;matrix[2]=-sp;
            matrix[3]=sp*sr*cy-cr*sy;matrix[4]=sp*sr*sy+cr*cy;matrix[5]=cp*sr;
            matrix[6]=sp*cr*cy+sr*sy;matrix[7]=sp*cr*sy-sr*cy;matrix[8]=cp*cr;
            matrix[9]=pose[0];matrix[10]=pose[1];matrix[11]=pose[2];
        }
    }
    final List<Model> models;
    final int instances,uniqueTriangles;
    final Map<Integer,Placement> byEntity;
    final long potentialTriangles;
    private PropInstances(List<Model> models,int instances,int unique,long potential){
        this.models=models;this.instances=instances;uniqueTriangles=unique;potentialTriangles=potential;
        Map<Integer,Placement> index=new HashMap<>();
        for(Model model:models)for(Placement p:model.placements)if(p.entityId>=0)index.put(p.entityId,p);
        byEntity=Collections.unmodifiableMap(index);
    }
    static PropInstances empty(){return new PropInstances(Collections.emptyList(),0,0,0);}
    static PropInstances read(byte[] asset,byte[] map,BspTextures textures)throws IOException{
        if(asset.length<48)throw new IOException("APM3 header");
        ByteBuffer b=ByteBuffer.wrap(asset).order(ByteOrder.LITTLE_ENDIAN);
        int magic=b.getInt(),nm=b.getInt(),np=b.getInt();
        boolean linked=magic==0x344d5041;
        if((!linked&&magic!=0x334d5041)||nm<1||nm>256||np<1||np>8192)throw new IOException("APM3 counts");
        byte[] expected=new byte[32];b.get(expected);
        try{
            if(!Arrays.equals(expected,MessageDigest.getInstance("SHA-256").digest(map)))throw new IOException("APM3 map mismatch");
        }catch(NoSuchAlgorithmException e){throw new IOException(e);}
        int count=b.getInt();
        if(count<0||count>768)throw new IOException("APM3 materials");
        int[] slots=new int[count+1];slots[0]=-1;
        for(int i=1;i<=count;i++){
            if(b.remaining()<2)throw new IOException("APM3 material name");
            int len=Short.toUnsignedInt(b.getShort());
            if(len<1||len>1024||len>b.remaining())throw new IOException("APM3 material bounds");
            byte[] raw=new byte[len];b.get(raw);
            int slot=textures==null?0:textures.slotName(new String(raw,StandardCharsets.UTF_8));
            slots[i]=slot>0?slot:-1;
        }
        List<Model> models=new ArrayList<>();int total=0;
        for(int i=0;i<nm;i++){
            if(b.remaining()<4)throw new IOException("APM3 mesh header");
            int n=b.getInt();
            if(n<1||n>65536||total+n>250000||b.remaining()<n*72L)throw new IOException("APM3 mesh bounds");
            total+=n;
            float[] xyz=new float[n*9],uv=new float[n*9];
            for(int k=0;k<xyz.length;k++){
                xyz[k]=b.getFloat();
                if(!Float.isFinite(xyz[k])||Math.abs(xyz[k])>1e6)throw new IOException("APM3 vertex");
            }
            for(int k=0;k<uv.length;k+=3){
                float u=b.getFloat(),v=b.getFloat(),id=b.getFloat();
                if(!Float.isFinite(u)||!Float.isFinite(v)||Math.abs(u)>1e6||Math.abs(v)>1e6||!Float.isFinite(id)||id!=(int)id||id<0||id>=slots.length)
                    throw new IOException("APM3 UV");
                uv[k]=u;uv[k+1]=v;uv[k+2]=slots[(int)id];
            }
            models.add(new Model(xyz,uv));
        }
        if(b.remaining()!=np*(linked?32L:28L))throw new IOException("APM3 placement length");
        long potential=0;Set<Integer> ids=new HashSet<>();
        for(int i=0;i<np;i++){
            int model=b.getInt();
            if(model<0||model>=models.size())throw new IOException("APM3 placement index");
            float[] pose=new float[6];
            for(int k=0;k<6;k++){
                pose[k]=b.getFloat();
                if(!Float.isFinite(pose[k])||Math.abs(pose[k])>1e7)throw new IOException("APM3 pose");
            }
            int entityId=linked?b.getInt():-1;
            if(entityId < -1||entityId>=100000||(entityId>=0&&!ids.add(entityId)))throw new IOException("APM4 entity ID");
            Model m=models.get(model);m.placements.add(new Placement(m,pose,entityId));potential+=m.triangles();
        }
        return new PropInstances(models,np,total,potential);
    }
}
