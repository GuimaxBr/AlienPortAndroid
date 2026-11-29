package br.guimax.alienport;

import java.nio.*;
import java.io.*;

/** Single-style LDR BSP lightmaps with bounded atlas packing. */
final class BspLightmaps implements SourceFiles.LightLookup {
    static final int SIZE=2048;
    final byte[] rgb=new byte[SIZE*SIZE*3];
    private final ByteBuffer samples,hdrSamples,hdrFaces;
    private int x,y,row;
    int mapped,missing,ldrMapped,hdrMapped;
    private BspLightmaps(ByteBuffer samples,ByteBuffer hdrSamples,ByteBuffer hdrFaces){
        this.samples=samples;this.hdrSamples=hdrSamples;this.hdrFaces=hdrFaces;
    }
    private static ByteBuffer lump(byte[] data,int id,int stride){
        ByteBuffer empty=ByteBuffer.allocate(0).order(ByteOrder.LITTLE_ENDIAN);
        if(data.length<1036)return empty;
        ByteBuffer h=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
        int p=8+id*16,o=h.getInt(p),n=h.getInt(p+4);
        if(o<0||n<0||n%stride!=0||(long)o+n>data.length||h.getInt(p+12)!=0)return empty;
        return ByteBuffer.wrap(data,o,n).slice().order(ByteOrder.LITTLE_ENDIAN);
    }
    static BspLightmaps read(byte[] data){
        return new BspLightmaps(lump(data,8,4),lump(data,53,4),lump(data,58,56));
    }
    private static boolean valid(ByteBuffer faces,int p,int flags,ByteBuffer samples){
        int off=faces.getInt(p+20),w=faces.getInt(p+36),h=faces.getInt(p+40);
        return off>=0&&(flags&0x400)==0&&Byte.toUnsignedInt(faces.get(p+16))!=255&&w>=0&&h>=0&&w<512&&h<512
            &&(long)off+4L*(w+1)*(h+1)<=samples.limit();
    }
    static int decode(int channel,int exponent){
        // RGBExp32 -> approximate display-space irradiance, deliberately not Source HDR tonemapping.
        double linear=Math.scalb(channel/255.0,exponent);
        return (int)Math.round(255*Math.pow(Math.min(1,linear),1.0/2.2));
    }
    static final class Tile implements SourceFiles.LightTile {
        final int x,y,w,h,minS,minT;
        Tile(int x,int y,int w,int h,int minS,int minT){this.x=x;this.y=y;this.w=w;this.h=h;this.minS=minS;this.minT=minT;}
        public void uv(float[] xyz,int offset,ByteBuffer tex,int t,float[] dst){
            float s=tex.getFloat(t+44)-minS,v=tex.getFloat(t+60)-minT;
            for(int i=0;i<3;i++){s+=xyz[offset+i]*tex.getFloat(t+32+i*4);v+=xyz[offset+i]*tex.getFloat(t+48+i*4);}
            if(Float.isFinite(s)&&Float.isFinite(v)){
                dst[offset]=(x+.5f+Math.max(0,Math.min(w-1,s)))/SIZE;
                dst[offset+1]=(y+.5f+Math.max(0,Math.min(h-1,v)))/SIZE;
                dst[offset+2]=1;
            }
        }
    }
    public Tile face(ByteBuffer faces,int p,int flags){
        ByteBuffer source=samples;
        boolean hdr=false;
        if(!valid(faces,p,flags,source)){
            // HDR face offsets may differ; only pair by index if topology matches.
            if(hdrFaces.limit()!=faces.limit()||hdrFaces.limit()<p+56){missing++;return null;}
            for(int k=0;k<16;k++)if(faces.get(p+k)!=hdrFaces.get(p+k)){missing++;return null;}
            if(!valid(hdrFaces,p,flags,hdrSamples)){missing++;return null;}
            faces=hdrFaces;source=hdrSamples;hdr=true;
        }
        int off=faces.getInt(p+20),w=faces.getInt(p+36)+1,h=faces.getInt(p+40)+1;
        if(x+w>SIZE){x=0;y+=row;row=0;}
        if(y+h>SIZE){missing++;return null;}
        Tile tile=new Tile(x,y,w,h,faces.getInt(p+28),faces.getInt(p+32));
        for(int j=0;j<h;j++)for(int i=0;i<w;i++){
            int a=off+4*(j*w+i),b=3*((y+j)*SIZE+x+i),exp=source.get(a+3);
            for(int k=0;k<3;k++)rgb[b+k]=(byte)decode(Byte.toUnsignedInt(source.get(a+k)),exp);
        }
        x+=w;row=Math.max(row,h);mapped++;if(hdr)hdrMapped++;else ldrMapped++;
        return tile;
    }
}
