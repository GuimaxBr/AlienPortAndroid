package br.guimax.alienport;

import android.app.Activity;
import android.os.Bundle;
import android.os.Build;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Button;
import android.widget.ScrollView;
import android.view.ViewGroup;
import java.io.File;

public final class MainActivity extends Activity {
    private static native String runProbe(String path, String version);
    private TextView report;
    private LinearLayout layout;
    private MapView map;
    private android.widget.FrameLayout root,play;
    private ScrollView scroll;
    private TouchStick stick,aimStick;
    private Button playButton;
    private Button toggle;
    private LinearLayout cameraControls;
    private Button cameraButton;
    private int cameraMode,previousOrientation;
    private Button detailButton;
    private String mapDetails="",mapSummary="";
    private boolean detailsVisible;
    private final java.util.concurrent.ExecutorService io = java.util.concurrent.Executors.newSingleThreadExecutor();
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(32, 64, 32, 32);
        TextView title = new TextView(this);
        title.setText("AlienPort — diagnóstico nativo (não é o jogo)");
        title.setTextSize(22);
        layout.addView(title);
        Button button = new Button(this);
        button.setText("Executar testes de integração");
        layout.addView(button);
        report = new TextView(this);
        report.setTextIsSelectable(true);
        layout.addView(report);
        detailButton=new Button(this);detailButton.setText("Detalhes do mapa");
        detailButton.setVisibility(android.view.View.GONE);
        detailButton.setOnClickListener(v->{detailsVisible=!detailsVisible;report.setText(detailsVisible?mapDetails:mapSummary);});
        layout.addView(detailButton);
        Button open = new Button(this);
        open.setText("Abrir BSP ou VPK");
        layout.addView(open);
        open.setOnClickListener(v -> {
            android.content.Intent intent = new android.content.Intent(android.content.Intent.ACTION_OPEN_DOCUMENT);
            intent.setType("*/*");
            intent.addCategory(android.content.Intent.CATEGORY_OPENABLE);
            startActivityForResult(intent, 41);
        });
        Button original = new Button(this);
        original.setText("Abrir mapa original incluído");
        try (java.io.InputStream ignored = getAssets().open("original_map.bsp")) {
            original.setEnabled(true);
        } catch (java.io.IOException e) {
            original.setEnabled(false);
            original.setText("Sem mapa incluído — compilação pública");
        }
        layout.addView(original);
        original.setOnClickListener(v -> {
            report.setText("Lendo mapa original...");
            io.execute(() -> {
                try (java.io.InputStream in = getAssets().open("original_map.bsp");
                     java.io.InputStream info = getAssets().open("original_map.txt")) {
                    String name = new String(SourceFiles.read(info), java.nio.charset.StandardCharsets.UTF_8);
                    loadMap(SourceFiles.read(in), name);
                } catch (Exception e) {
                    runOnUiThread(() -> { if (!isDestroyed() && !isFinishing()) report.setText("Falha: " + e.getMessage()); });
                }
            });
        });
        scroll = new ScrollView(this);
        scroll.addView(layout, new ScrollView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root=new android.widget.FrameLayout(this);root.addView(scroll,new android.widget.FrameLayout.LayoutParams(-1,-1));setContentView(root);
        button.setOnClickListener(v -> test());
        test();
    }
    @Override protected void onActivityResult(int request, int result, android.content.Intent data) {
        super.onActivityResult(request, result, data);
        if (request != 41 || result != RESULT_OK || data == null || data.getData() == null) return;
        android.net.Uri uri = data.getData();
        report.setText("Lendo arquivo...");
        io.execute(() -> {
            try (java.io.InputStream in = getContentResolver().openInputStream(uri)) {
                if (in == null) throw new java.io.IOException("Arquivo indisponível");
                byte[] bytes = SourceFiles.read(in);
                if (bytes.length >= 4 && bytes[0] == 'V' && bytes[1] == 'B' && bytes[2] == 'S' && bytes[3] == 'P') {
                    loadMap(bytes, "Arquivo selecionado");
                } else {
                    String info = SourceFiles.vpkIndex(bytes);
                    runOnUiThread(() -> { if (!isDestroyed() && !isFinishing()) { removeMap(); report.setText(info); } });
                }
            } catch (Exception e) {
                runOnUiThread(() -> { if (!isDestroyed() && !isFinishing()) report.setText("Falha: " + e.getMessage()); });
            }
        });
    }
    private void loadMap(byte[] bytes, String name) throws java.io.IOException {
        float[] edges = SourceFiles.bspEdges(bytes);
        final BspMetadata metadata = BspMetadata.read(bytes);
        BspCollision parsedCollision;
        try{parsedCollision=BspCollision.read(bytes);}catch(java.io.IOException e){parsedCollision=null;}
        final BspCollision collision=parsedCollision;
        final BspTextures textures = BspTextures.read(bytes,metadata,asset -> {
            try(java.io.InputStream in=getAssets().open(asset)){return SourceFiles.read(in);}
        });
        final BspLightmaps lightmaps=BspLightmaps.read(bytes);
        SourceFiles.Mesh parsed;
        String warning;
        try { parsed=SourceFiles.bspMesh(bytes,textures,lightmaps); warning=""; }
        catch(java.io.IOException e) {
            try { parsed=new SourceFiles.Mesh(SourceFiles.bspTriangles(bytes),new float[0]);warning="\nTexturas indisponíveis: "+e.getMessage(); }
            catch(java.io.IOException fallback){parsed=new SourceFiles.Mesh(new float[0],new float[0]);warning="\nModo sólido indisponível: "+fallback.getMessage();}
        }
        textures.files.clear();
        PropPreview props=PropPreview.empty();
        PropInstances instances=PropInstances.empty();
        try(java.io.InputStream in=getAssets().open("preview_props.bin")){
            byte[] asset=SourceFiles.read(in);
            if(asset.length>=4&&(asset[3]=='3'||asset[3]=='4'))instances=PropInstances.read(asset,bytes,textures);
            else props=PropPreview.read(asset,bytes,textures);
        }catch(java.io.IOException ignored){}
        ActorPreview loadedActor=null;
        try(java.io.InputStream in=getAssets().open("preview_actor.bin")){loadedActor=ActorPreview.read(SourceFiles.read(in),bytes,textures);}catch(java.io.IOException ignored){}
        final ActorPreview actor=loadedActor;
        ActorPreview loadedMarine=null;
        try(java.io.InputStream in=getAssets().open("preview_marine.bin")){loadedMarine=ActorPreview.read(SourceFiles.read(in),bytes,textures);}catch(java.io.IOException ignored){}
        final ActorPreview marine=loadedMarine;
        final PropInstances modelInstances=instances;
        final int propCount=props.instances+instances.instances, worldTriangles=parsed.xyz.length/9;
        final SourceFiles.Mesh mesh=props.combine(parsed);
        final String note=warning+"\nDisplacements: "+parsed.dispFaces+" | Ignorados: "+parsed.skippedDisps;
        runOnUiThread(() -> showMap(edges,mesh.xyz,name+note,metadata,mesh.uv,textures,collision,propCount,worldTriangles,modelInstances,mesh.lightUV,lightmaps,actor,marine));
    }
    private void showMap(float[] edges, float[] triangles, String name, BspMetadata metadata, float[] uv, BspTextures textures, BspCollision collision,int propCount,int worldTriangles,PropInstances instances,float[] lightUV,BspLightmaps lightmaps,ActorPreview actor,ActorPreview marine) {
        if (isDestroyed() || isFinishing()) return;
        removeMap();
        android.app.ActivityManager am = (android.app.ActivityManager)getSystemService(ACTIVITY_SERVICE);
        if (am.getDeviceConfigurationInfo().reqGlEsVersion < 0x30000) {
            report.setText("BSP válido; OpenGL ES 3 indisponível"); return;
        }
        int linkedDoors=0;
        for(BspMetadata.DoorDef door:metadata.doorDefs)if(instances.byEntity.containsKey(door.entityIndex))linkedDoors++;
        mapDetails=name + "\nBSP: " + edges.length/6 + " arestas, " + triangles.length/9 + " triângulos."
                + "\nEntidades: " + metadata.entities + " | Materiais: " + metadata.materials
                + "\nPak interno: " + metadata.embeddedMaterials + " VMT / " + metadata.embeddedTextures + " VTF"
                + "\nTexturas aplicáveis: " + textures.loaded + " | Sem textura: " + textures.unavailable
                + "\nCâmera: " + (metadata.spawn==null?"centro estimado":metadata.spawnClass)
                + "\nBrushes estáticos: "+(collision==null?"indisponível":collision.count)
                + "\nObjetos estáticos: "+propCount+" | Tipos: "+instances.models.size()
                + "\nLightmaps LDR: "+lightmaps.ldrMapped+" | HDR: "+lightmaps.hdrMapped+" | Sem: "+lightmaps.missing
                + "\nPontos de câmera: "+metadata.cameraPoints.size()+" | Pontos NPC: "+metadata.npcSpawns.size()
                + "\nClasses de entidades: "+metadata.entityClasses.size()+" | Conexões I/O: "+metadata.entityOutputs.size()+" | Volumes: "+metadata.triggerVolumes.size()+" | Portas: "+metadata.doorDefs.size()+" | Vinculadas: "+linkedDoors;
        mapSummary=name.split("\\r?\\n",2)[0]+" | "+worldTriangles+" triângulos BSP"
                +"\nTexturas: "+textures.loaded+" | Objetos: "+propCount+" | Colisão: "+(collision!=null&&collision.count>0?"sim":"não");
        detailsVisible=false;report.setText(mapSummary);detailButton.setVisibility(android.view.View.VISIBLE);
        map = new MapView(this, edges, triangles, metadata.spawn, uv, textures.rgba,collision,metadata.cameraPoints,instances,lightUV,lightmaps.rgb,actor,marine,metadata);
        cameraMode=0;
        if (triangles.length>0) {
            toggle = new Button(this);
            toggle.setText("Alternar sólido / wireframe");
            toggle.setOnClickListener(v -> { if (map != null) map.toggleMode(); });
            layout.addView(toggle);
        }
        cameraControls=new LinearLayout(this);
        cameraControls.setOrientation(LinearLayout.VERTICAL);
        cameraButton=new Button(this);
        cameraButton.setText("Câmera: externa");
        cameraButton.setOnClickListener(v -> {
            cameraMode=(cameraMode+1)%3;
            map.setCameraMode(cameraMode);
            cameraButton.setText(cameraMode==0?"Câmera: externa":cameraMode==1?"Câmera: interna":"Câmera: tática");
            for(int i=1;i<cameraControls.getChildCount();i++)
                cameraControls.getChildAt(i).setVisibility(cameraMode==0?android.view.View.GONE:android.view.View.VISIBLE);
        });
        cameraControls.addView(cameraButton);
        LinearLayout row=new LinearLayout(this);
        addMove(row,"←",0,-1,0);addMove(row,"↑",1,0,0);
        addMove(row,"↓",-1,0,0);addMove(row,"→",0,1,0);
        cameraControls.addView(row);
        LinearLayout height=new LinearLayout(this);
        addMove(height,"Subir",0,0,1);addMove(height,"Descer",0,0,-1);
        Button reset=new Button(this);reset.setText("Reset");
        reset.setOnClickListener(v -> map.resetCamera());
        height.addView(reset,new LinearLayout.LayoutParams(0,-2,1));
        cameraControls.addView(height);
        LinearLayout options=new LinearLayout(this);
        Button near=new Button(this);near.setText("Zoom +");near.setOnClickListener(v->map.zoom(.8f));
        Button far=new Button(this);far.setText("Zoom −");far.setOnClickListener(v->map.zoom(1.25f));
        options.addView(near,new LinearLayout.LayoutParams(0,-2,1));
        options.addView(far,new LinearLayout.LayoutParams(0,-2,1));
        android.widget.CheckBox clip=new android.widget.CheckBox(this);clip.setText("Colisão");clip.setChecked(collision!=null&&collision.count>0);
        clip.setEnabled(collision!=null&&collision.count>0);clip.setOnCheckedChangeListener((v,checked)->map.setCollision(checked));
        options.addView(clip,new LinearLayout.LayoutParams(0,-2,1));cameraControls.addView(options);
        LinearLayout inspect=new LinearLayout(this);
        Button next=new Button(this);next.setText("Próximo ponto");next.setOnClickListener(v->map.nextPoint());
        next.setEnabled(!metadata.cameraPoints.isEmpty());
        Button cut=new Button(this);cut.setText("Teto");cut.setOnClickListener(v->map.toggleCut());
        Button texture=new Button(this);texture.setText("Textura");texture.setOnClickListener(v->map.toggleTexture());
        inspect.addView(next,new LinearLayout.LayoutParams(0,-2,1));
        inspect.addView(cut,new LinearLayout.LayoutParams(0,-2,1));
        inspect.addView(texture,new LinearLayout.LayoutParams(0,-2,1));cameraControls.addView(inspect);
        LinearLayout perf=new LinearLayout(this);
        Button light=new Button(this);light.setText("Luz original");light.setEnabled(lightmaps.mapped>0);light.setOnClickListener(v->map.toggleLight());
        Button bench=new Button(this);bench.setText("Benchmark 120");bench.setOnClickListener(v->map.benchmark());
        perf.addView(light,new LinearLayout.LayoutParams(0,-2,1));perf.addView(bench,new LinearLayout.LayoutParams(0,-2,1));cameraControls.addView(perf);
        Button quality=new Button(this);quality.setText("Qualidade: média");
        quality.setOnClickListener(v->{String label=quality.getText().toString();if(label.endsWith("média")){quality.setText("Qualidade: alta");map.setQuality(350000);}else if(label.endsWith("alta")){quality.setText("Qualidade: baixa");map.setQuality(80000);}else{quality.setText("Qualidade: média");map.setQuality(200000);}});
        cameraControls.addView(quality);quality.setVisibility(android.view.View.GONE);
        Button actorButton=new Button(this);actorButton.setText(actor==null&&marine==null?"Personagem indisponível":"Ativar / ocultar personagem");actorButton.setEnabled(actor!=null||marine!=null);
        actorButton.setOnClickListener(v->map.toggleActor());cameraControls.addView(actorButton);actorButton.setVisibility(android.view.View.GONE);
        LinearLayout actorControls=new LinearLayout(this);actorControls.setOrientation(LinearLayout.VERTICAL);
        Button select=new Button(this);select.setText(marine!=null?"Personagem: Marine":"Personagem: Drone");
        select.setEnabled(actor!=null&&marine!=null);
        select.setOnClickListener(v->{boolean chooseMarine=select.getText().toString().endsWith("Drone");select.setText(chooseMarine?"Personagem: Marine":"Personagem: Drone");map.selectActor(chooseMarine);});
        actorControls.addView(select);
        LinearLayout actorRow=new LinearLayout(this);
        String[] labels={"←","↑","↓","→"};
        float[][] directions={{0,-1},{1,0},{-1,0},{0,1}};
        for(int i=0;i<4;i++){
            final float forward=directions[i][0],right=directions[i][1];
            Button b=new Button(this);b.setText(labels[i]);b.setEnabled(actor!=null||marine!=null);
            b.setOnClickListener(v->map.moveActor(forward,right));
            actorRow.addView(b,new LinearLayout.LayoutParams(0,-2,1));
        }
        actorControls.addView(actorRow);
        LinearLayout actorOptions=new LinearLayout(this);
        android.widget.CheckBox follow=new android.widget.CheckBox(this);follow.setText("Seguir personagem");follow.setChecked(true);
        follow.setEnabled(actor!=null||marine!=null);follow.setOnCheckedChangeListener((v,checked)->map.followActor(checked));
        Button actorReset=new Button(this);actorReset.setText("Reset personagem");actorReset.setEnabled(actor!=null||marine!=null);actorReset.setOnClickListener(v->map.resetActor());
        actorOptions.addView(follow,new LinearLayout.LayoutParams(0,-2,1));actorOptions.addView(actorReset,new LinearLayout.LayoutParams(0,-2,1));
        actorControls.addView(actorOptions);cameraControls.addView(actorControls);actorControls.setVisibility(android.view.View.GONE);
        perf.setVisibility(android.view.View.GONE);
        row.setVisibility(android.view.View.GONE);height.setVisibility(android.view.View.GONE);options.setVisibility(android.view.View.GONE);inspect.setVisibility(android.view.View.GONE);
        playButton=new Button(this);playButton.setText("Explorar em tela cheia");playButton.setEnabled(actor!=null||marine!=null);playButton.setOnClickListener(v->enterPlay());layout.addView(playButton);
        layout.addView(map, new LinearLayout.LayoutParams(-1, dp(280)));
        layout.addView(cameraControls);
    }
    private int dp(float n){return (int)(n*getResources().getDisplayMetrics().density+.5f);}
    private void enterPlay(){
        if(map==null||play!=null)return;
        layout.removeView(map);
        scroll.setVisibility(android.view.View.GONE);
        play=new android.widget.FrameLayout(this);play.setMotionEventSplittingEnabled(true);
        root.addView(play,new android.widget.FrameLayout.LayoutParams(-1,-1));
        play.addView(map,new android.widget.FrameLayout.LayoutParams(-1,-1));
        stick=new TouchStick(this,(forward,right)->{if(map!=null)map.steerActor(forward,right);});
        android.widget.FrameLayout.LayoutParams s=new android.widget.FrameLayout.LayoutParams(dp(156),dp(156),android.view.Gravity.BOTTOM|android.view.Gravity.LEFT);
        s.setMargins(dp(12),0,0,dp(16));play.addView(stick,s);
        aimStick=new TouchStick(this,(forward,right)->{if(map!=null)map.aimActor(forward,right);});aimStick.setContentDescription("Joystick de mira");
        android.widget.FrameLayout.LayoutParams a=new android.widget.FrameLayout.LayoutParams(dp(156),dp(156),android.view.Gravity.BOTTOM|android.view.Gravity.RIGHT);
        a.setMargins(0,0,dp(12),dp(16));play.addView(aimStick,a);
        LinearLayout toolbar=new LinearLayout(this);
        toolbar.setGravity(android.view.Gravity.CENTER_VERTICAL);
        toolbar.setBackgroundColor(0x99303b45);
        Button back=new Button(this);back.setText("Voltar");back.setOnClickListener(v->exitPlay());
        Button near=new Button(this);near.setText("+");near.setOnClickListener(v->map.zoom(.8f));
        Button far=new Button(this);far.setText("−");far.setOnClickListener(v->map.zoom(1.25f));
        Button reset=new Button(this);reset.setText("Reset");reset.setOnClickListener(v->map.resetActor());
        toolbar.addView(back);toolbar.addView(near,new LinearLayout.LayoutParams(dp(48),-2));toolbar.addView(far,new LinearLayout.LayoutParams(dp(48),-2));toolbar.addView(reset);
        Button npc=new Button(this);npc.setText("NPCs");npc.setOnClickListener(v->map.toggleNpcs());toolbar.addView(npc);
        Button fire=new Button(this);fire.setText("Atirar");fire.setOnClickListener(v->map.fire());
        fire.setOnTouchListener((v,event)->{int action=event.getActionMasked();if(action==android.view.MotionEvent.ACTION_DOWN){map.holdFire(true);v.setPressed(true);return true;}if(action==android.view.MotionEvent.ACTION_UP||action==android.view.MotionEvent.ACTION_CANCEL){map.holdFire(false);v.setPressed(false);return true;}return true;});toolbar.addView(fire);
        Button reload=new Button(this);reload.setText("Recarregar");reload.setOnClickListener(v->map.reload());toolbar.addView(reload);
        android.widget.FrameLayout.LayoutParams t=new android.widget.FrameLayout.LayoutParams(-1,-2,android.view.Gravity.TOP);
        play.addView(toolbar,t);
        TextView label=new TextView(this);label.setText("EXPLORAÇÃO EXPERIMENTAL");label.setTextColor(0xffdce9ed);label.setTextSize(11);label.setPadding(dp(8),dp(4),dp(8),dp(4));label.setBackgroundColor(0x99303b45);
        android.widget.FrameLayout.LayoutParams l=new android.widget.FrameLayout.LayoutParams(-2,-2,android.view.Gravity.TOP|android.view.Gravity.CENTER_HORIZONTAL);l.setMargins(0,dp(58),0,0);play.addView(label,l);
        label.post(new Runnable(){public void run(){if(play==null||label.getParent()!=play||map==null)return;label.setText(map.combatHud());label.postDelayed(this,150);}});
        previousOrientation=getRequestedOrientation();
        setRequestedOrientation(android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        getWindow().getDecorView().setSystemUiVisibility(5894);
        map.enterPlay();cameraMode=2;cameraButton.setText("Câmera: tática");
        for(int i=1;i<cameraControls.getChildCount();i++)cameraControls.getChildAt(i).setVisibility(android.view.View.VISIBLE);
    }
    private void exitPlay(){
        if(play==null)return;
        if(stick!=null)stick.release();if(aimStick!=null)aimStick.release();map.exitPlay();
        play.removeView(map);root.removeView(play);play=null;stick=null;aimStick=null;
        int index=layout.indexOfChild(cameraControls);
        layout.addView(map,Math.max(0,index),new LinearLayout.LayoutParams(-1,dp(280)));
        scroll.setVisibility(android.view.View.VISIBLE);
        getWindow().getDecorView().setSystemUiVisibility(0);
        setRequestedOrientation(previousOrientation);
    }
    @Override public void onConfigurationChanged(android.content.res.Configuration config){
        super.onConfigurationChanged(config);
        if(stick!=null)stick.release();if(aimStick!=null)aimStick.release();
        if(play!=null)getWindow().getDecorView().setSystemUiVisibility(5894);
        if(map!=null){map.holdFire(false);map.requestRender();}
    }
    @Override public void onBackPressed(){if(play!=null){exitPlay();return;}super.onBackPressed();}
    private void addMove(LinearLayout row,String label,float forward,float right,float up) {
        Button b=new Button(this);
        b.setText(label);
        b.setOnClickListener(v -> {if(map!=null)map.move(forward,right,up);});
        row.addView(b,new LinearLayout.LayoutParams(0,-2,1));
    }
    private void removeMap() {
        exitPlay();
        if(playButton!=null){layout.removeView(playButton);playButton=null;}
        detailButton.setVisibility(android.view.View.GONE);
        if(cameraControls!=null){layout.removeView(cameraControls);cameraControls=null;cameraButton=null;}
        if (toggle != null) { layout.removeView(toggle); toggle = null; }
        if (map != null) { map.onPause(); map.releaseAudio(); layout.removeView(map); map = null; }
    }
    @Override protected void onPause() { if(stick!=null)stick.release();if(aimStick!=null)aimStick.release();if (map != null) {map.holdFire(false);map.onPause();} super.onPause(); }
    @Override protected void onResume() { super.onResume(); if (map != null) map.onResume(); }
    @Override protected void onDestroy() { removeMap(); io.shutdownNow(); super.onDestroy(); }
    private void test() {
        detailButton.setVisibility(android.view.View.GONE);
        try {
            System.loadLibrary("alien_diagnostics");
            String dir = getApplicationInfo().nativeLibraryDir;
            String fixture = new File(dir, "libfixture.so").getAbsolutePath();
            String missing = new File(dir, "libno_factory.so").getAbsolutePath();
            report.setText("ABI: " + String.join(", ", Build.SUPPORTED_ABIS)
                + "\nAndroid API: " + Build.VERSION.SDK_INT
                + "\n\nEsperado: aceita\n" + runProbe(fixture, "PortProbe001")
                + "\n\nEsperado: rejeita\n" + runProbe(fixture, "VEngineServer022")
                + "\n\nEsperado: factory ausente\n" + runProbe(missing, "PortProbe001")
                + "\n\nEsperado: falha de carregamento\n" + runProbe(new File(dir, "libabsent_probe.so").getAbsolutePath(), "PortProbe001"));
        } catch (UnsatisfiedLinkError | RuntimeException e) {
            report.setText("Falha de integração: " + e);
        }
    }
}
