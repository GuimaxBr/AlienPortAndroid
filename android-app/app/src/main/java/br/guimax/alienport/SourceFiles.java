package br.guimax.alienport;

import java.io.*;
import java.nio.*;
import java.util.*;

public final class SourceFiles {
    private SourceFiles() {}
    public static final int MAX_BYTES = 64 * 1024 * 1024;
    public static byte[] read(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[32768];
        int n;
        while ((n = in.read(buf)) != -1) {
            if (n > MAX_BYTES - out.size()) throw new IOException("Arquivo excede 64 MiB");
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }
    private static ByteBuffer buffer(byte[] data) { return ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN); }
    private static void require(boolean ok, String message) throws IOException {
        if (!ok) throw new IOException(message);
    }
    private static ByteBuffer lump(byte[] data, ByteBuffer header, int index, int stride) throws IOException {
        int p = 8 + index * 16;
        int offset = header.getInt(p), size = header.getInt(p + 4);
        require(offset >= 0 && size >= 0 && (long)offset + size <= data.length, "Lump fora do arquivo: " + index);
        require(header.getInt(p + 12) == 0, "Lump comprimido não suportado: " + index);
        require(size % stride == 0, "Lump desalinhado: " + index);
        return ByteBuffer.wrap(data, offset, size).slice().order(ByteOrder.LITTLE_ENDIAN);
    }
    public static float[] bspEdges(byte[] data) throws IOException {
        require(data.length >= 1036, "Cabeçalho BSP incompleto");
        ByteBuffer h = buffer(data);
        require(h.getInt(0) == 0x50534256, "Não é VBSP");
        int version = h.getInt(4);
        require(version >= 19 && version <= 21, "Versão BSP não suportada: " + version);
        ByteBuffer vertices = lump(data, h, 3, 12);
        ByteBuffer edges = lump(data, h, 12, 4);
        int count = edges.remaining() / 4;
        require(count > 0 && count <= 300000, "Quantidade de arestas fora do limite");
        float[] xyz = new float[count * 6];
        int vertexCount = vertices.remaining() / 12;
        for (int i = 0; i < count * 2; i++) {
            int vertex = Short.toUnsignedInt(edges.getShort());
            require(vertex < vertexCount, "Índice de vértice inválido");
            for (int axis = 0; axis < 3; axis++) {
                float f = vertices.getFloat(vertex * 12 + axis * 4);
                require(Float.isFinite(f) && Math.abs(f) <= 10000000f, "Coordenada inválida");
                xyz[i * 3 + axis] = f;
            }
        }
        return xyz;
    }
    private static String string(ByteBuffer b) throws IOException {
        StringBuilder s = new StringBuilder();
        while (b.hasRemaining()) {
            int c = Byte.toUnsignedInt(b.get());
            if (c == 0) return s.toString();
            require(s.length() < 4096, "Nome VPK longo");
            s.append((char)c);
        }
        throw new IOException("Árvore VPK truncada");
    }
    public static String vpkIndex(byte[] data) throws IOException {
        require(data.length >= 12, "Cabeçalho VPK incompleto");
        ByteBuffer h = buffer(data);
        require(h.getInt() == 0x55aa1234, "Não é VPK");
        int version = h.getInt(), treeSize = h.getInt();
        int start = version == 1 ? 12 : 28;
        require((version == 1 || version == 2) && treeSize > 0 && (long)start + treeSize <= data.length, "Cabeçalho/árvore VPK inválido");
        ByteBuffer b = ByteBuffer.wrap(data, start, treeSize).slice().order(ByteOrder.LITTLE_ENDIAN);
        StringBuilder sample = new StringBuilder();
        int entries = 0;
        for (String ext; !(ext = string(b)).isEmpty();) {
            for (String path; !(path = string(b)).isEmpty();) {
                for (String name; !(name = string(b)).isEmpty();) {
                    require(b.remaining() >= 18, "Entrada VPK truncada");
                    b.getInt(); int preload = Short.toUnsignedInt(b.getShort());
                    int archive = Short.toUnsignedInt(b.getShort());
                    long offset = Integer.toUnsignedLong(b.getInt()), length = Integer.toUnsignedLong(b.getInt());
                    require(Short.toUnsignedInt(b.getShort()) == 65535 && preload <= b.remaining(), "Entrada VPK inválida");
                    b.position(b.position() + preload);
                    if (archive == 0x7fff) require((long)start + treeSize + offset + length <= data.length, "Dados VPK internos truncados");
                    require(++entries <= 500000, "Limite de entradas VPK");
                    if (entries <= 30) sample.append(path.equals(" ") ? "" : path + "/").append(name).append(ext.equals(" ") ? "" : "." + ext).append(" [").append(archive).append("]\n");
                }
            }
        }
        require(!b.hasRemaining(), "Dados extras na árvore VPK");
        return "VPK v" + version + " — " + entries + " entradas\n" + sample;
    }
}
