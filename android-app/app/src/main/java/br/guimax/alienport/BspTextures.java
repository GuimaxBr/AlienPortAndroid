package br.guimax.alienport;

import java.io.*;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.regex.*;

final class BspTextures implements SourceFiles.TextureLookup {
    static final int TILE=64, GRID=32, SIZE=TILE*GRID;
    final byte[] rgba=new byte[SIZE*SIZE*4];
    final Map<String,Integer> slots=new HashMap<>();
    final Map<String,byte[]> files=new HashMap<>();
    final List<String> names;
    int loaded, unavailable;
    interface Provider { byte[] read(String name) throws IOException; }
    private Provider provider;
    private static final Pattern BASE=Pattern.compile("(?im)(?:\"\\$basetexture\"|\\$basetexture)\\s+\"?([^\"\\s{}]+)");
    private BspTextures(List<String> names){this.names=names;}
    private static String key(String s){return s.replace('\\','/').toLowerCase(Locale.ROOT);}
    static BspTextures read(byte[] data,BspMetadata meta,Provider provider){
        BspTextures out=new BspTextures(meta.materialNames);
        out.provider=provider;
        // Standard BSP pakfiles use stored ZIP entries. Ignore unsupported compression.
        try{
            ByteBuffer h=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
            int p=8+40*16, off=h.getInt(p), size=h.getInt(p+4);
            if(off<0||size<0||(long)off+size>data.length||h.getInt(p+12)!=0)return out;
            ByteBuffer z=ByteBuffer.wrap(data,off,size).slice().order(ByteOrder.LITTLE_ENDIAN);
            int eocd=-1;
            for(int i=size-22;i>=Math.max(0,size-65557);i--)
                if(z.getInt(i)==0x06054b50&&i+22+Short.toUnsignedInt(z.getShort(i+20))==size){eocd=i;break;}
            if(eocd<0||z.getShort(eocd+4)!=0||z.getShort(eocd+6)!=0)return out;
            int n=Short.toUnsignedInt(z.getShort(eocd+10)), pos=z.getInt(eocd+16);
            long total=0;
            for(int i=0;i<n&&pos>=0&&pos<=size-46&&z.getInt(pos)==0x02014b50;i++){
                int len=Short.toUnsignedInt(z.getShort(pos+28)), extra=Short.toUnsignedInt(z.getShort(pos+30)), comment=Short.toUnsignedInt(z.getShort(pos+32));
                long next=(long)pos+46+len+extra+comment;
                if(next>size)break;
                int local=z.getInt(pos+42), compressed=z.getInt(pos+20), plain=z.getInt(pos+24);
                if(len<=1024&&local>=0&&local<=size-30&&z.getInt(local)==0x04034b50&&z.getShort(pos+10)==0&&
                    (z.getShort(pos+8)&1)==0&&compressed==plain&&plain>=0&&plain<=8*1024*1024&&total+plain<=24*1024*1024){
                    String name=key(new String(data,off+pos+46,len,StandardCharsets.UTF_8));
                    long start=(long)local+30+Short.toUnsignedInt(z.getShort(local+26))+Short.toUnsignedInt(z.getShort(local+28));
                    if(name.startsWith("materials/")&&(name.endsWith(".vmt")||name.endsWith(".vtf"))&&start+plain<=size){
                        out.files.put(name,Arrays.copyOfRange(data,off+(int)start,off+(int)start+plain));total+=plain;
                    }
                }
                pos=(int)next;
            }
        }catch(RuntimeException ignored){}
        return out;
    }
    public int slot(int nameId){
        if(nameId<0||nameId>=names.size())return 0;
        return slotName(names.get(nameId));
    }
    int slotName(String reference){
        String material=key(reference);
        Integer previous=slots.get(material);
        if(previous!=null)return previous;
        int slot=0;
        if(!material.isEmpty()&&loaded<GRID*GRID-1){
            byte[] vtf=null,pixels=null;
            if(provider!=null)try{
                byte[] hash=java.security.MessageDigest.getInstance("SHA-256").digest(material.getBytes(StandardCharsets.UTF_8));
                StringBuilder hex=new StringBuilder();
                for(byte value:hash)hex.append(String.format(Locale.ROOT,"%02x",value&255));
                try{
                    byte[] tile=provider.read("preview_materials/"+hex+".rgba");
                    if(tile.length==TILE*TILE*4)pixels=tile;
                }catch(IOException ignored){}
                if(pixels==null)vtf=provider.read("preview_materials/"+hex+".vtf");
            }catch(IOException|java.security.NoSuchAlgorithmException ignored){}
            if(vtf==null&&pixels==null){
                byte[] vmt=files.get("materials/"+material+".vmt");
                if(vmt!=null&&vmt.length<=65536){
                    Matcher m=BASE.matcher(new String(vmt,StandardCharsets.UTF_8));
                    if(m.find()){
                        String name=key(m.group(1));
                        vtf=files.get("materials/"+name+(name.endsWith(".vtf")?"":".vtf"));
                    }
                }
            }
            if(pixels!=null||vtf!=null)try{
                if(pixels==null)pixels=VtfPreview.tile(vtf,TILE);
                slot=++loaded;
                int tx=(slot%GRID)*TILE,ty=(slot/GRID)*TILE;
                for(int y=0;y<TILE;y++)System.arraycopy(pixels,y*TILE*4,rgba,((ty+y)*SIZE+tx)*4,TILE*4);
            }catch(IOException ignored){}
        }
        if(slot==0)unavailable++;
        slots.put(material,slot);
        return slot;
    }
}
