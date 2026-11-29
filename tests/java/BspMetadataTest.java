package br.guimax.alienport;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.io.*;
import java.util.zip.*;

public class BspMetadataTest {
    static void check(boolean value) {if(!value) throw new AssertionError();}
    static void lump(ByteBuffer b,int id,int off,int size){b.putInt(8+id*16,off);b.putInt(12+id*16,size);}
    public static void main(String[] args) throws Exception {
        byte[] entities=("{\n\"classname\" \"worldspawn\"\n}\n{\n\"classname\" \"info_player_start\"\n"+
            "\"origin\" \"10 20 30\"\n\"angles\" \"0 90 0\"\n}\n").getBytes(StandardCharsets.UTF_8);
        byte[] names="metal/test\0wood/test\0".getBytes(StandardCharsets.UTF_8);
        ByteArrayOutputStream packed=new ByteArrayOutputStream();
        try(ZipOutputStream zip=new ZipOutputStream(packed)){
            for(String name:new String[]{"materials/test.vmt","materials/test.vtf"}){
                zip.putNextEntry(new ZipEntry(name));zip.write(1);zip.closeEntry();
            }
        }
        int a=1036,b=a+entities.length,c=b+names.length,d=c+8;
        byte[] pak=packed.toByteArray();
        ByteBuffer data=ByteBuffer.allocate(d+pak.length).order(ByteOrder.LITTLE_ENDIAN);
        data.putInt(0,0x50534256);data.putInt(4,20);
        lump(data,0,a,entities.length);lump(data,43,b,names.length);lump(data,44,c,8);lump(data,40,d,pak.length);
        data.position(a);data.put(entities).put(names).putInt(0).putInt(11).put(pak);
        BspMetadata m=BspMetadata.read(data.array());
        check(m.entities==2&&m.materials==2&&m.embeddedMaterials==1&&m.embeddedTextures==1);
        check(m.materialNames.get(1).equals("wood/test"));
        check(m.spawn[0]==10&&m.spawn[1]==20&&m.spawn[2]==78&&m.spawn[3]==90);
        check(BspMetadata.read(new byte[1]).spawn==null);
        String sep=String.valueOf((char)27);
        String io="{\"classname\" \"trigger_once\" \"targetname\" \"start\" "+
            "\"OnTrigger\" \"door,Open,,0,-1\" "+
            "\"OnTrigger\" \"spawn,Enable,,1.5,1\" "+
            "\"OnTrigger\" \"relay"+sep+"Trigger"+sep+"a,b"+sep+"0"+sep+"-1\" "+
            "\"OnTrigger\" \"bad,Open,,NaN,1\" }";
        byte[] ioBytes=io.getBytes(StandardCharsets.UTF_8);
        ByteBuffer ioData=ByteBuffer.allocate(1036+ioBytes.length).order(ByteOrder.LITTLE_ENDIAN);
        ioData.putInt(0,0x50534256);lump(ioData,0,1036,ioBytes.length);
        ioData.position(1036);ioData.put(ioBytes);
        BspMetadata im=BspMetadata.read(ioData.array());
        check(im.entityClasses.get("trigger_once")==1&&im.entityOutputs.size()==3);
        check(im.entityOutputs.get(0).target.equals("door")&&im.entityOutputs.get(0).times==-1);
        check(im.entityOutputs.get(1).target.equals("spawn")&&im.entityOutputs.get(1).delay==1.5f);
        check(im.entityOutputs.get(2).parameter.equals("a,b")&&im.entityOutputs.get(2).sourceName.equals("start"));
        ByteBuffer vtf=ByteBuffer.allocate(88).order(ByteOrder.LITTLE_ENDIAN);
        vtf.putInt(0,0x00465456);vtf.putInt(4,7);vtf.putInt(8,2);vtf.putInt(12,80);
        vtf.putShort(16,(short)4);vtf.putShort(18,(short)4);vtf.putShort(24,(short)1);
        vtf.putInt(52,13);vtf.put(56,(byte)1);vtf.putShort(63,(short)1);
        vtf.putShort(80,(short)0xf800);vtf.putShort(82,(short)0x07e0);
        byte[] tile=VtfPreview.tile(vtf.array(),4);
        check(tile.length==64&&(tile[0]&255)==255&&tile[1]==0&&tile[2]==0);
        try{VtfPreview.tile(new byte[4],4);throw new AssertionError("truncated VTF accepted");}catch(IOException expected){}
        System.out.println("BSP metadata and VTF fixtures passed");
    }
}
