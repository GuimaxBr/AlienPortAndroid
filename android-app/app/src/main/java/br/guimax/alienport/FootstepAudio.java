package br.guimax.alienport;
import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.media.AudioAttributes;
import android.media.SoundPool;
import android.util.Log;
import java.io.IOException;
import java.util.*;

/** Original short WAV samples, used only during diagnostic grounded motion. */
final class FootstepAudio {
    private final SoundPool pool;
    private final ArrayList<Integer> marine=new ArrayList<>(),drone=new ArrayList<>(),shot=new ArrayList<>(),reload=new ArrayList<>(),attack=new ArrayList<>(),death=new ArrayList<>();
    private final Set<Integer> ready=new HashSet<>();
    private boolean paused,released;
    private int index;
    FootstepAudio(Context context){
        pool=new SoundPool.Builder().setMaxStreams(6).setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build();
        pool.setOnLoadCompleteListener((p,id,status)->{synchronized(this){if(!released&&status==0){ready.add(id);Log.i("AlienPortAudio","loaded sample="+id);}}});
        load(context,"marine",4,marine);load(context,"drone",2,drone);load(context,"shot",1,shot);load(context,"reload",1,reload);load(context,"attack",2,attack);load(context,"death",1,death);
    }
    private void load(Context context,String prefix,int count,List<Integer> out){
        for(int i=0;i<count;i++)try(AssetFileDescriptor fd=context.getAssets().openFd("preview_audio/"+prefix+i+".wav")){
            int id=pool.load(fd,1);if(id>0)out.add(id);
        }catch(IOException|RuntimeException ignored){}
    }
    synchronized void step(boolean human){
        if(paused||released)return;
        List<Integer> list=human?marine:drone;
        if(list.isEmpty())return;
        for(int i=0;i<list.size();i++){
            int id=list.get((index++&0x7fffffff)%list.size());
            if(!ready.contains(id))continue;
            int stream=pool.play(id,.4f,.4f,1,0,1);
            if(stream!=0)Log.i("AlienPortAudio","step actor="+(human?"marine":"drone")+" stream="+stream);
            return;
        }
    }
    synchronized void event(String event){
        if(paused||released)return;
        List<Integer> list;
        switch(event){case "shot":list=shot;break;case "reload":list=reload;break;case "attack":list=attack;break;case "death":list=death;break;default:return;}
        if(list.isEmpty())return;
        int id=list.get((index++&0x7fffffff)%list.size());
        if(!ready.contains(id))return;
        int stream=pool.play(id,.55f,.55f,2,0,1);
        if(stream!=0)Log.i("AlienPortAudio","event="+event+" stream="+stream);
    }
    synchronized void pause(){if(!released){paused=true;pool.autoPause();}}
    synchronized void resume(){if(!released){paused=false;}}
    synchronized void release(){if(!released){released=true;ready.clear();pool.release();}}
}
