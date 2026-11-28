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
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout layout = new LinearLayout(this);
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
        ScrollView scroll = new ScrollView(this);
        scroll.addView(layout, new ScrollView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        setContentView(scroll);
        button.setOnClickListener(v -> test());
        test();
    }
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
