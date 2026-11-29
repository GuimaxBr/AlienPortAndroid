package br.guimax.alienport;
import java.nio.*;
import java.nio.charset.StandardCharsets;

public class MapEventRuntimeTest {
    static void check(boolean ok){if(!ok)throw new AssertionError("map event runtime");}
    static BspMetadata meta(String entities){
        byte[] data=entities.getBytes(StandardCharsets.UTF_8);
        ByteBuffer b=ByteBuffer.allocate(1036+data.length).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(0,0x50534256);b.putInt(8,1036);b.putInt(12,data.length);b.position(1036);b.put(data);
        return BspMetadata.read(b.array());
    }
    public static void main(String[] args){
        MapEventRuntime r=new MapEventRuntime(meta(
            "{\"classname\" \"logic_auto\" \"OnMapSpawn\" \"first,Trigger,,0,1\"}"+
            "{\"classname\" \"logic_relay\" \"targetname\" \"first\" \"OnTrigger\" \"second,Enable,,0,-1\" \"OnTrigger\" \"second,Trigger,,0.25,1\"}"+
            "{\"classname\" \"logic_relay\" \"targetname\" \"second\" \"StartDisabled\" \"1\" \"OnTrigger\" \"missing,Open,,0,-1\"}"));
        r.mapStart();check(r.pending()==1);
        check(r.tick(0));check(r.delivered==2&&r.pending()==1);
        r.tick(.1f);r.tick(.1f);check(r.delivered==2);
        r.tick(.1f);check(r.delivered==3&&r.unresolved==1&&r.pending()==0);
        r.mapStart();r.tick(0);check(r.delivered==3);
        r.reset();r.mapStart();r.tick(0);check(r.delivered==2);
        MapEventRuntime loop=new MapEventRuntime(meta("{\"classname\" \"logic_relay\" \"targetname\" \"loop\" \"OnTrigger\" \"!self,Trigger,,0,-1\"}"));
        loop.trigger(0);loop.tick(0);check(loop.delivered==128&&loop.dropped>0&&loop.pending()==0);
        MapEventRuntime once=new MapEventRuntime(meta("{\"classname\" \"trigger_once\" \"OnTrigger\" \"door,Open,,0,-1\"}{\"classname\" \"func_door\" \"targetname\" \"door\"}"));
        once.trigger(0);once.trigger(0);once.tick(0);check(once.doorCommands==1&&once.doorRequest(1)==MapEventRuntime.DoorRequest.OPEN&&once.unsupported==0);
        MapEventRuntime door=new MapEventRuntime(meta(
            "{\"classname\" \"logic_relay\" \"OnTrigger\" \"d,Lock,,0,1\" \"OnTrigger\" \"d,Open,,0,1\" \"OnTrigger\" \"d,Unlock,,0,1\" \"OnTrigger\" \"d,Open,,0,1\" \"OnTrigger\" \"d,Toggle,,0,1\"}"+
            "{\"classname\" \"func_door\" \"targetname\" \"d\" \"OnFullyClosed\" \"missing,Trigger,,0,-1\"}"));
        door.trigger(0);door.tick(0);
        check(door.doorCommands==5&&door.blockedDoorCommands==1&&door.doorRequest(1)==MapEventRuntime.DoorRequest.CLOSE&&door.unresolved==0);
        door.reset();check(door.doorRequest(1)==MapEventRuntime.DoorRequest.UNKNOWN&&door.doorCommands==0);
        String brush="{\"classname\" \"trigger_multiple\" \"model\" \"*1\" \"origin\" \"100 0 0\" \"OnTrigger\" \"relay,Trigger,,0,-1\"}"+
            "{\"classname\" \"logic_relay\" \"targetname\" \"relay\"}";
        byte[] raw=brush.getBytes(StandardCharsets.UTF_8);
        ByteBuffer b=ByteBuffer.allocate(1036+raw.length+96).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(0,0x50534256);b.putInt(8,1036);b.putInt(12,raw.length);
        int offset=1036+raw.length;
        b.putInt(8+14*16,offset);b.putInt(12+14*16,96);
        b.position(1036);b.put(raw);b.position(offset+48);
        for(float f:new float[]{-20,-20,0,20,20,64})b.putFloat(f);
        BspMetadata physical=BspMetadata.read(b.array());
        check(physical.triggerVolumes.size()==1);
        MapEventRuntime touch=new MapEventRuntime(physical);
        touch.updateTouches(0,0,0);touch.tick(0);check(touch.entered==0);
        touch.updateTouches(100,0,0);touch.tick(0);check(touch.entered==1&&touch.delivered==1);
        touch.updateTouches(100,0,0);touch.tick(0);check(touch.delivered==1);
        touch.updateTouches(100,0,100);touch.updateTouches(100,0,0);touch.tick(0);check(touch.entered==2&&touch.delivered==2);
        touch.reset();check(touch.entered==0);
        System.out.println("Map event queue, delay, reset, loop and trigger volume and door request fixtures passed");
    }
}
