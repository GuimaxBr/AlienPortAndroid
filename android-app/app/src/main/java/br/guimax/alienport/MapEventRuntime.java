package br.guimax.alienport;
import java.util.*;

/** Independent, bounded subset of map I/O. No native Source ABI or physical entity effects. */
final class MapEventRuntime {
    private static final int MAX_PENDING=2048, MAX_STEP=128;
    private final List<BspMetadata.EntityDef> defs;
    private final List<BspMetadata.TriggerVolume> volumes;
    private final Set<Integer> touching=new HashSet<>();
    int entered;
    enum DoorRequest {UNKNOWN,OPEN,CLOSE}
    private final Map<Integer,DoorRequest> doors=new HashMap<>();
    private final Set<Integer> doorLocks=new HashSet<>();
    int doorCommands,blockedDoorCommands;
    DoorRequest doorRequest(int id){return doors.getOrDefault(id,DoorRequest.UNKNOWN);}
    private final Map<Integer,BspMetadata.EntityDef> byId=new HashMap<>();
    private final Map<String,List<Integer>> names=new HashMap<>();
    private final Map<Integer,List<Integer>> outgoing=new HashMap<>();
    private final List<BspMetadata.EntityOutput> outputs;
    private final int[] remaining;
    private final Set<Integer> disabled=new HashSet<>(), once=new HashSet<>();
    private final PriorityQueue<Event> queue=new PriorityQueue<>((a,b)->{
        int c=Double.compare(a.due,b.due);return c!=0?c:Long.compare(a.order,b.order);
    });
    private double clock;
    private long serial;
    int delivered,unsupported,unresolved,dropped;
    private static final class Event {
        final double due;final long order;final BspMetadata.EntityOutput output;
        Event(double due,long order,BspMetadata.EntityOutput output){this.due=due;this.order=order;this.output=output;}
    }
    MapEventRuntime(BspMetadata meta){
        volumes=meta.triggerVolumes;defs=meta.entityDefs;outputs=meta.entityOutputs;remaining=new int[outputs.size()];
        for(BspMetadata.EntityDef d:defs){
            byId.put(d.index,d);
            if(!d.name.isEmpty())names.computeIfAbsent(key(d.name),k->new ArrayList<>()).add(d.index);
        }
        for(int i=0;i<outputs.size();i++)outgoing.computeIfAbsent(outputs.get(i).entityIndex,k->new ArrayList<>()).add(i);
        for(BspMetadata.DoorDef d:meta.doorDefs)doors.put(d.entityIndex,DoorRequest.UNKNOWN);
        reset();
    }
    private static String key(String s){return s.toLowerCase(Locale.ROOT);}
    void reset(){
        queue.clear();disabled.clear();once.clear();touching.clear();entered=0;clock=0;serial=0;
        delivered=unsupported=unresolved=dropped=0;
        doors.replaceAll((id,request)->DoorRequest.UNKNOWN);doorLocks.clear();doorCommands=blockedDoorCommands=0;
        for(BspMetadata.EntityDef d:defs)if(d.disabled)disabled.add(d.index);
        for(int i=0;i<outputs.size();i++)remaining[i]=outputs.get(i).times;
    }
    void mapStart(){
        for(BspMetadata.EntityDef d:defs)if("logic_auto".equals(d.cls))emit(d.index,"OnMapSpawn");
    }
    void emit(int id,String event){
        if(disabled.contains(id))return;
        for(int i:outgoing.getOrDefault(id,Collections.emptyList())){
            BspMetadata.EntityOutput o=outputs.get(i);
            if(remaining[i]==0||!o.event.equalsIgnoreCase(event))continue;
            if(queue.size()>=MAX_PENDING){dropped++;continue;}
            queue.add(new Event(clock+o.delay,serial++,o));
            if(remaining[i]>0)remaining[i]--;
        }
    }
    void trigger(int id){
        BspMetadata.EntityDef d=byId.get(id);
        if(d==null||disabled.contains(id))return;
        if("logic_relay".equals(d.cls)||"trigger_multiple".equals(d.cls))emit(id,"OnTrigger");
        else if("trigger_once".equals(d.cls)&&once.add(id))emit(id,"OnTrigger");
    }
    void updateTouches(float x,float y,float z){
        if(!Float.isFinite(x)||!Float.isFinite(y)||!Float.isFinite(z))return;
        for(BspMetadata.TriggerVolume v:volumes){
            int id=v.entityIndex;
            boolean active=!disabled.contains(id)&&!once.contains(id)&&v.touches(x,y,z);
            if(active&&touching.add(id)){entered++;emit(id,"OnStartTouch");trigger(id);}
            else if(!active&&touching.remove(id)&&!once.contains(id))emit(id,"OnEndTouch");
        }
    }
    // Record requested state only. Never emit completion outputs before geometry moves.
    private boolean doorInput(int id,String input){
        if(!doors.containsKey(id))return false;
        if("lock".equals(input)){doorLocks.add(id);doorCommands++;return true;}
        if("unlock".equals(input)){doorLocks.remove(id);doorCommands++;return true;}
        DoorRequest desired;
        if("open".equals(input))desired=DoorRequest.OPEN;
        else if("close".equals(input))desired=DoorRequest.CLOSE;
        else if("toggle".equals(input)&&doorRequest(id)!=DoorRequest.UNKNOWN)
            desired=doorRequest(id)==DoorRequest.OPEN?DoorRequest.CLOSE:DoorRequest.OPEN;
        else return false;
        doorCommands++;
        if(doorLocks.contains(id)){blockedDoorCommands++;return true;}
        doors.put(id,desired);return true;
    }
    private void dispatch(Event e){
        BspMetadata.EntityOutput o=e.output;
        List<Integer> targets="!self".equalsIgnoreCase(o.target)?
            Collections.singletonList(o.entityIndex):names.get(key(o.target));
        if(targets==null){unresolved++;return;}
        // A shared targetname may resolve to several entities. Cap per-event fanout.
        for(int j=0;j<Math.min(targets.size(),128);j++){
            int id=targets.get(j);BspMetadata.EntityDef d=byId.get(id);
            if(d==null){unresolved++;continue;}
            boolean relay="logic_relay".equals(d.cls), trigger="trigger_once".equals(d.cls)||"trigger_multiple".equals(d.cls);
            String input=key(o.input);
            if((relay||trigger)&&"enable".equals(input)){disabled.remove(id);delivered++;}
            else if((relay||trigger)&&"disable".equals(input)){disabled.add(id);delivered++;}
            else if(relay&&"trigger".equals(input)){trigger(id);delivered++;}
            else if(relay&&"toggle".equals(input)){if(!disabled.remove(id))disabled.add(id);delivered++;}
            else if(doorInput(id,input))delivered++;
            else unsupported++;
        }
        if(targets.size()>128)dropped+=targets.size()-128;
    }
    boolean tick(float dt){
        if(Float.isFinite(dt)&&dt>0)clock+=Math.min(.1f,dt);
        int n=0;
        while(n<MAX_STEP&&!queue.isEmpty()&&queue.peek().due<=clock){
            dispatch(queue.remove());n++;
        }
        // Prevent unbounded zero-delay relay loops from stalling a frame.
        if(n==MAX_STEP&&!queue.isEmpty()&&queue.peek().due<=clock){
            while(!queue.isEmpty()&&queue.peek().due<=clock){queue.remove();dropped++;}
        }
        return !queue.isEmpty();
    }
    int pending(){return queue.size();}
    String summary(){return "Gat "+entered+" | I/O "+delivered+" | pend "+pending()+" | n/s "+unsupported+" | alvo? "+unresolved+" | portas req "+doorCommands+" | desc "+dropped;}
}
