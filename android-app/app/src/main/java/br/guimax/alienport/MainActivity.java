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
                    float[] edges = SourceFiles.bspEdges(SourceFiles.read(in));
                    runOnUiThread(() -> showMap(edges, name));
                } catch (Exception e) {
                    runOnUiThread(() -> { if (!isDestroyed() && !isFinishing()) report.setText("Falha: " + e.getMessage()); });
                }
            });
        });
        ScrollView scroll = new ScrollView(this);
        scroll.addView(layout, new ScrollView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        setContentView(scroll);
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
                    float[] edges = SourceFiles.bspEdges(bytes);
                    runOnUiThread(() -> showMap(edges, "Arquivo selecionado"));
                } else {
                    String info = SourceFiles.vpkIndex(bytes);
                    runOnUiThread(() -> { if (!isDestroyed() && !isFinishing()) { removeMap(); report.setText(info); } });
                }
            } catch (Exception e) {
                runOnUiThread(() -> { if (!isDestroyed() && !isFinishing()) report.setText("Falha: " + e.getMessage()); });
            }
        });
    }
    private void showMap(float[] edges, String name) {
        if (isDestroyed() || isFinishing()) return;
        removeMap();
        android.app.ActivityManager am = (android.app.ActivityManager)getSystemService(ACTIVITY_SERVICE);
        if (am.getDeviceConfigurationInfo().reqGlEsVersion < 0x30000) {
            report.setText("BSP válido; OpenGL ES 3 indisponível"); return;
        }
        report.setText(name + "\nBSP: " + edges.length/6 + " arestas. Arraste para girar.");
        map = new MapView(this, edges);
        layout.addView(map, new LinearLayout.LayoutParams(-1, (int)(360*getResources().getDisplayMetrics().density)));
    }
    private void removeMap() {
        if (map != null) { map.onPause(); layout.removeView(map); map = null; }
    }
    @Override protected void onPause() { if (map != null) map.onPause(); super.onPause(); }
    @Override protected void onResume() { super.onResume(); if (map != null) map.onResume(); }
    @Override protected void onDestroy() { removeMap(); io.shutdownNow(); super.onDestroy(); }
    private void test() {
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
