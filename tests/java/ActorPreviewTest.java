package br.guimax.alienport;
import java.nio.*;
import java.security.*;
import java.io.IOException;
public class ActorPreviewTest {
 public static void main(String[] args)throws Exception{
  byte[] map={1,2};
  ByteBuffer b=ByteBuffer.allocate(54+1+36*4).order(ByteOrder.LITTLE_ENDIAN);
  b.putInt(0x32415041).putInt(1).putInt(2).putFloat(20).put(MessageDigest.getInstance("SHA-256").digest(map)).putInt(0).putShort((short)1).put((byte)'x');
  for(int i=0;i<9;i++)b.putFloat(0);
  for(int i=0;i<27;i++)b.putFloat(i);
  ActorPreview p=ActorPreview.read(b.array(),map,null);
  if(!p.idle||p.frames!=2||p.xyz.length!=27||p.xyz[26]!=26)throw new AssertionError();
  try{ActorPreview.read(java.util.Arrays.copyOf(b.array(),b.capacity()-4),map,null);throw new AssertionError();}catch(IOException expected){}
  System.out.println("Actor idle cache fixture passed");
 }
}
