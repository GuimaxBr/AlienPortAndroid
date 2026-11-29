package br.guimax.alienport;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.regex.*;
import java.util.zip.*;

final class BspMetadata {
    final float[] spawn; // x,y,z (eye), yaw in Source coordinates
    final String spawnClass;
    final List<float[]> cameraPoints;
    final List<NpcSpawn> npcSpawns;
    final List<EntityOutput> entityOutputs;
    final List<EntityDef> entityDefs;
    final List<TriggerVolume> triggerVolumes;
    final List<DoorDef> doorDefs;
    static final class DoorDef {
        final int entityIndex,modelIndex,spawnFlags;final String cls,name,model;
        DoorDef(int id,Map<String,String> fields){
            entityIndex=id;cls=fields.getOrDefault("classname","");name=fields.getOrDefault("targetname","");model=fields.getOrDefault("model","");
            int index=-1,flags=0;
            try{if(model.startsWith("*"))index=Integer.parseInt(model.substring(1));}catch(NumberFormatException ignored){}
            try{flags=Integer.parseInt(fields.getOrDefault("spawnflags","0"));}catch(NumberFormatException ignored){}
            modelIndex=index>0?index:-1;spawnFlags=flags;
        }
    }
    static boolean doorClass(String cls){return "func_door".equals(cls)||"func_door_rotating".equals(cls)||"prop_door_rotating".equals(cls)||"asw_door".equals(cls);}
    static final class TriggerVolume {
        final int entityIndex;final float minX,minY,minZ,maxX,maxY,maxZ;
        TriggerVolume(int id,float[] b){entityIndex=id;minX=b[0];minY=b[1];minZ=b[2];maxX=b[3];maxY=b[4];maxZ=b[5];}
        boolean touches(float x,float y,float z){return x+10>=minX&&x-10<=maxX&&y+10>=minY&&y-10<=maxY&&z+48>=minZ&&z<=maxZ;}
    }
    private static TriggerVolume triggerVolume(int id,Map<String,String> fields,ByteBuffer models){
        if(models==null)return null;
        String model=fields.get("model");if(model==null||!model.startsWith("*"))return null;
        try{
            int index=Integer.parseInt(model.substring(1));if(index<=0||index>=models.limit()/48)return null;
            float[] angles=vector(fields.get("angles"),3);if(fields.containsKey("angles")&&(angles==null||Math.abs(angles[0])+Math.abs(angles[1])+Math.abs(angles[2])>.001f))return null;
            // Parent transforms and rotated submodels require full entity geometry support.
            if(!fields.getOrDefault("parentname","").isEmpty())return null;
            float[] origin=vector(fields.get("origin"),3);if(origin==null){if(fields.containsKey("origin"))return null;origin=new float[3];}
            float[] b=new float[6];for(int i=0;i<6;i++){b[i]=models.getFloat(index*48+i*4)+origin[i%3];if(!Float.isFinite(b[i])||Math.abs(b[i])>1e7f)return null;}
            for(int i=0;i<3;i++)if(b[i]>=b[i+3])return null;
            return new TriggerVolume(id,b);
        }catch(NumberFormatException e){return null;}
    }
    static final class EntityDef {
        final int index; final String cls,name; final boolean disabled;
        EntityDef(int index,String cls,String name,boolean disabled){this.index=index;this.cls=cls;this.name=name;this.disabled=disabled;}
    }
    final Map<String,Integer> entityClasses;
    static final class EntityOutput {
        final int entityIndex, times;
        final String sourceClass, sourceName, event, target, input, parameter;
        final float delay;
        EntityOutput(int entityIndex,String sourceClass,String sourceName,String event,String target,String input,String parameter,float delay,int times){
            this.entityIndex=entityIndex;this.sourceClass=sourceClass;this.sourceName=sourceName;
            this.event=event;this.target=target;this.input=input;this.parameter=parameter;this.delay=delay;this.times=times;
        }
    }
    private static EntityOutput output(int index,Map<String,String> fields,String event,String value){
        // Source BSP supports ESC-separated outputs and legacy comma-separated outputs.
        String separator=value.indexOf(27)>=0?String.valueOf((char)27):",";
        String[] parts=value.split(Pattern.quote(separator),-1);
        if(parts.length!=5||parts[0].isEmpty()||parts[1].isEmpty())return null;
        try{
            float delay=Float.parseFloat(parts[3]);int times=Integer.parseInt(parts[4]);
            if(!Float.isFinite(delay)||delay<0||times< -1)return null;
            return new EntityOutput(index,fields.getOrDefault("classname",""),fields.getOrDefault("targetname",""),event,parts[0],parts[1],parts[2],delay,times);
        }catch(NumberFormatException ex){return null;}
    }
    static final class NpcSpawn {
        final float x,y,z,yaw;
        final boolean direct;
        final int count,maxLive;
        NpcSpawn(float x,float y,float z,float yaw,boolean direct,int count,int maxLive){this.x=x;this.y=y;this.z=z;this.yaw=yaw;this.direct=direct;this.count=count;this.maxLive=maxLive;}
    }
    private static int bounded(String s,int fallback){try{return Math.max(0,Math.min(10000,Integer.parseInt(s)));}catch(NumberFormatException e){return fallback;}}
    final int entities, materials, embeddedMaterials, embeddedTextures;
    final List<String> materialNames;

    private BspMetadata(float[] spawn,String spawnClass,int entities,List<String> names,int vmt,int vtf,List<float[]> cameraPoints,List<NpcSpawn> npcSpawns,List<EntityOutput> entityOutputs,Map<String,Integer> entityClasses,List<EntityDef> entityDefs,List<TriggerVolume> triggerVolumes,List<DoorDef> doorDefs) {
        this.spawn=spawn; this.spawnClass=spawnClass; this.entities=entities;
        materialNames=Collections.unmodifiableList(names); materials=names.size();
        embeddedMaterials=vmt; embeddedTextures=vtf;
        this.cameraPoints=Collections.unmodifiableList(cameraPoints);this.npcSpawns=Collections.unmodifiableList(npcSpawns);
        this.entityOutputs=Collections.unmodifiableList(entityOutputs);this.entityClasses=Collections.unmodifiableMap(entityClasses);this.entityDefs=Collections.unmodifiableList(entityDefs);this.triggerVolumes=Collections.unmodifiableList(triggerVolumes);this.doorDefs=Collections.unmodifiableList(doorDefs);
    }
    private static ByteBuffer lump(byte[] bytes,int id) throws IOException {
        if(bytes.length<1036) throw new IOException("BSP header");
        ByteBuffer h=ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
        if(h.getInt(0)!=0x50534256) throw new IOException("VBSP magic");
        int p=8+id*16, off=h.getInt(p), size=h.getInt(p+4);
        if(off<0||size<0||(long)off+size>bytes.length||h.getInt(p+12)!=0)
            throw new IOException("BSP lump "+id);
        return ByteBuffer.wrap(bytes,off,size).slice().order(ByteOrder.LITTLE_ENDIAN);
    }
    private static final Pattern TOKEN=Pattern.compile("\"([^\"\\r\\n]{0,8192})\"|([{}])");
    private static float[] vector(String s,int n) {
        if(s==null) return null;
        String[] a=s.trim().split("\\s+");
        if(a.length!=n) return null;
        float[] v=new float[n];
        try { for(int i=0;i<n;i++){v[i]=Float.parseFloat(a[i]);if(!Float.isFinite(v[i])||Math.abs(v[i])>10000000) return null;} }
        catch(NumberFormatException e){return null;}
        return v;
    }
    static BspMetadata read(byte[] bytes) {
        int entities=0, priority=-1, vmt=0, vtf=0;
        float[] spawn=null; String spawnClass="";
        List<String> names=new ArrayList<>();
        List<float[]> starts=new ArrayList<>(),nodes=new ArrayList<>();
        List<NpcSpawn> npcSpawns=new ArrayList<>();
        List<EntityOutput> entityOutputs=new ArrayList<>();Map<String,Integer> entityClasses=new TreeMap<>();
        List<TriggerVolume> triggerVolumes=new ArrayList<>();List<DoorDef> doorDefs=new ArrayList<>();ByteBuffer models=null;
        try{models=lump(bytes,14);if(models.remaining()%48!=0)models=null;}catch(IOException ignored){}
        List<String[]> outputs=new ArrayList<>();List<EntityDef> entityDefs=new ArrayList<>();
        try {
            ByteBuffer b=lump(bytes,0);
            if(b.remaining()>8*1024*1024) throw new IOException("Entity limit");
            String raw=StandardCharsets.UTF_8.decode(b).toString();
            Matcher m=TOKEN.matcher(raw);
            Map<String,String> fields=null; String key=null;
            while(m.find() && entities<100000) {
                String t=m.group(2);
                if("{".equals(t)){fields=new HashMap<>();outputs.clear();key=null;continue;}
                if("}".equals(t)){
                    if(fields!=null){
                        entities++;
                        String cls=fields.get("classname");
                        if(cls!=null){
                            entityClasses.merge(cls,1,Integer::sum);
                            if(entityDefs.size()<16384)entityDefs.add(new EntityDef(entities-1,cls,fields.getOrDefault("targetname",""),"1".equals(fields.get("StartDisabled"))));
                        }
                        if(doorDefs.size()<1024&&doorClass(cls))doorDefs.add(new DoorDef(entities-1,fields));
                        if(triggerVolumes.size()<1024&&("trigger_once".equals(cls)||"trigger_multiple".equals(cls))){
                            TriggerVolume v=triggerVolume(entities-1,fields,models);if(v!=null)triggerVolumes.add(v);
                        }
                        for(String[] pair:outputs){
                            if(entityOutputs.size()>=16384)break;
                            EntityOutput io=output(entities-1,fields,pair[0],pair[1]);if(io!=null)entityOutputs.add(io);
                        }
                        int rank="info_player_start".equals(cls)?3:"info_player_deathmatch".equals(cls)?2:
                            "info_player_marine_spawn".equals(cls)||"info_player_marine".equals(cls)?4:
                            "asw_marine_spawn".equals(cls)?4:-1;
                        float[] origin=vector(fields.get("origin"),3);
                        if(origin!=null&&npcSpawns.size()<1024&&("asw_spawner".equals(cls)||"asw_drone".equals(cls))){
                            float[] angles=vector(fields.get("angles"),3);boolean direct="asw_drone".equals(cls);
                            npcSpawns.add(new NpcSpawn(origin[0],origin[1],origin[2],angles==null?0:angles[1],direct,bounded(fields.get("NumAliens"),direct?1:0),bounded(fields.get("MaxLiveAliens"),direct?1:0)));
                        }
                        if(origin!=null&&(rank>=0||"info_node".equals(cls)||"info_node_hint".equals(cls))){
                            float[] angles=vector(fields.get("angles"),3),angle=vector(fields.get("angle"),1);
                            List<float[]> list=rank>=0?starts:nodes;
                            if(list.size()<256)list.add(new float[]{origin[0],origin[1],origin[2]+48,angles!=null?angles[1]:angle!=null?angle[0]:0});
                        }
                        if(rank>priority && origin!=null){
                            float[] angles=vector(fields.get("angles"),3);
                            float[] angle=vector(fields.get("angle"),1);
                            spawn=new float[]{origin[0],origin[1],origin[2]+48,angles!=null?angles[1]:angle!=null?angle[0]:0};
                            spawnClass=cls;priority=rank;
                        }
                    }
                    fields=null;key=null;continue;
                }
                if(fields==null) continue;
                if(key==null) key=m.group(1); else {
                    String value=m.group(1);
                    if(key.startsWith("On")&&outputs.size()<256&&entityOutputs.size()<16384)outputs.add(new String[]{key,value});
                    else if(fields.size()<256)fields.put(key,value);
                    key=null;
                }
            }
        } catch(IOException ignored){}
        try {
            ByteBuffer strings=lump(bytes,43), offsets=lump(bytes,44);
            if(offsets.remaining()%4!=0||offsets.remaining()/4>65536) throw new IOException("Material limit");
            while(offsets.hasRemaining()){
                int off=offsets.getInt();
                if(off<0||off>=strings.limit()){names.add("");continue;}
                int end=off;
                while(end<strings.limit()&&end-off<1024&&strings.get(end)!=0)end++;
                if(end>=strings.limit()||end-off>=1024){names.add("");continue;}
                byte[] s=new byte[end-off]; ByteBuffer copy=strings.duplicate();copy.position(off);copy.get(s);
                names.add(new String(s,StandardCharsets.UTF_8));
            }
        } catch(IOException ignored){}
        // Inspect ZIP central directory without decompressing embedded assets.
        try {
            ByteBuffer z=lump(bytes,40);
            int size=z.limit(), eocd=-1;
            for(int i=size-22;i>=Math.max(0,size-65557);i--)
                if(z.getInt(i)==0x06054b50 && i+22+Short.toUnsignedInt(z.getShort(i+20))==size){eocd=i;break;}
            if(eocd>=0 && z.getShort(eocd+4)==0 && z.getShort(eocd+6)==0){
                int n=Short.toUnsignedInt(z.getShort(eocd+10)), p=z.getInt(eocd+16);
                for(int i=0;i<n&&p>=0&&p<=size-46&&z.getInt(p)==0x02014b50;i++){
                    int len=Short.toUnsignedInt(z.getShort(p+28)), extra=Short.toUnsignedInt(z.getShort(p+30)), comment=Short.toUnsignedInt(z.getShort(p+32));
                    long next=(long)p+46+len+extra+comment;
                    if(next>size)break;
                    if(len<=1024){byte[] a=new byte[len];ByteBuffer c=z.duplicate();c.position(p+46);c.get(a);
                        String name=new String(a,StandardCharsets.UTF_8).toLowerCase(Locale.ROOT);
                        if(name.endsWith(".vmt"))vmt++;else if(name.endsWith(".vtf"))vtf++;}
                    p=(int)next;
                }
            }
        }catch(IOException ignored){}
        List<float[]> points=new ArrayList<>();
        if(spawn!=null)points.add(spawn);
        for(float[] point:starts)if(!Arrays.equals(point,spawn))points.add(point);
        points.addAll(nodes);
        return new BspMetadata(spawn,spawnClass,entities,names,vmt,vtf,points,npcSpawns,entityOutputs,entityClasses,entityDefs,triggerVolumes,doorDefs);
    }
}
