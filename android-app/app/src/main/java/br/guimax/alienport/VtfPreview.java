package br.guimax.alienport;

import java.io.IOException;
import java.nio.*;

final class VtfPreview {
    private static int u16(ByteBuffer b,int p){return Short.toUnsignedInt(b.getShort(p));}
    private static int u8(ByteBuffer b,int p){return Byte.toUnsignedInt(b.get(p));}
    private static void need(boolean ok) throws IOException {if(!ok) throw new IOException("VTF incompatível ou truncado");}
    private static long bytes(int f,int w,int h) throws IOException {
        switch(f){
            case 13:case 20:return ((w+3L)/4)*((h+3L)/4)*8;
            case 14:case 15:return ((w+3L)/4)*((h+3L)/4)*16;
            case 0:case 12:case 16:return (long)w*h*4;
            case 2:case 3:return (long)w*h*3;
            default:throw new IOException("Formato VTF "+f);
        }
    }
    private static int rgb565(int c){
        int r=(c>>11)&31,g=(c>>5)&63,b=c&31;
        return ((r*255/31)<<16)|((g*255/63)<<8)|(b*255/31);
    }
    private static int mix(int a,int b,int wa,int wb,int div){
        return (((((a>>16)&255)*wa+((b>>16)&255)*wb)/div)<<16) |
               (((((a>>8)&255)*wa+((b>>8)&255)*wb)/div)<<8) |
               (((a&255)*wa+(b&255)*wb)/div);
    }
    // Opaque preview of one frame, one face, one slice; nearest resample to fixed tile.
    static byte[] tile(byte[] data,int tile) throws IOException {
        need(data.length>=64&&tile>=1&&tile<=128);
        ByteBuffer b=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
        need(b.getInt(0)==0x00465456&&b.getInt(4)==7);
        int minor=b.getInt(8), header=b.getInt(12),w=u16(b,16),h=u16(b,18),flags=b.getInt(20);
        int frames=u16(b,24),format=b.getInt(52),mips=u8(b,56),lw=u8(b,61),lh=u8(b,62);
        need(minor>=0&&minor<=5&&header>=64&&header<=data.length&&w>0&&h>0&&w<=8192&&h<=8192&&
            frames==1&&(flags&0x4000)==0&&mips>=1&&mips<=15);
        if(minor>=2)need(header>=65&&u16(b,63)==1);
        long offset=header;
        if(minor<3){
            if(lw>0&&lh>0)offset+=bytes(b.getInt(57),lw,lh);
        }else{
            need(header>=80);
            int resources=b.getInt(68);need(resources>=0&&resources<=256&&80L+8L*resources<=header);
            offset=-1;
            for(int i=0;i<resources;i++){int p=80+i*8;
                if(u8(b,p)==0x30&&u8(b,p+1)==0&&u8(b,p+2)==0&&(u8(b,p+3)&2)==0)
                    offset=Integer.toUnsignedLong(b.getInt(p+4));
            }
            need(offset>=header);
        }
        int chosen=0;
        while(chosen<mips-1&&Math.max(w>>chosen,h>>chosen)>128)chosen++;
        for(int level=mips-1;level>chosen;level--)
            offset+=bytes(format,Math.max(1,w>>level),Math.max(1,h>>level));
        w=Math.max(1,w>>chosen);h=Math.max(1,h>>chosen);
        long size=bytes(format,w,h);need(offset>=0&&offset+size<=data.length);
        int start=(int)offset; byte[] out=new byte[tile*tile*4];
        for(int y=0;y<tile;y++)for(int x=0;x<tile;x++){
            int sx=x*w/tile,sy=y*h/tile,color;
            if(format==13||format==14||format==15||format==20){
                int block=(format==13||format==20)?8:16;
                int p=start+((sy/4)*((w+3)/4)+sx/4)*block+(block==16?8:0);
                int c0=u16(b,p),c1=u16(b,p+2),a=rgb565(c0),c=rgb565(c1);
                int idx=(b.getInt(p+4)>>>((sy%4*4+sx%4)*2))&3;
                color=idx==0?a:idx==1?c:(c0>c1||block==16)?(idx==2?mix(a,c,2,1,3):mix(a,c,1,2,3)):(idx==2?mix(a,c,1,1,2):0);
            }else{
                int stride=(format==2||format==3)?3:4,p=start+(sy*w+sx)*stride;
                boolean rgb=format==0||format==2;
                color=(u8(b,p+(rgb?0:2))<<16)|(u8(b,p+1)<<8)|u8(b,p+(rgb?2:0));
            }
            int q=(y*tile+x)*4;
            out[q]=(byte)(color>>16);out[q+1]=(byte)(color>>8);out[q+2]=(byte)color;out[q+3]=(byte)255;
        }
        return out;
    }
}
