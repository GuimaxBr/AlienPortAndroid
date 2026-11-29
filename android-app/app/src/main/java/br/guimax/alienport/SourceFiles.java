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
    static final class DispGrid {
        final float[] flat,xyz;
        final int[] triangles;
        DispGrid(float[] flat,float[] xyz,int[] triangles){this.flat=flat;this.xyz=xyz;this.triangles=triangles;}
    }
    // Full-resolution preview of the conventional 176-byte displacement record.
    // Collision and neighbor stitching are deliberately not implemented here.
    static DispGrid displacement(float[] corners,ByteBuffer info,ByteBuffer verts,ByteBuffer tags,int disp,int face) throws IOException {
        require(corners.length==12&&disp>=0&&disp<info.limit()/176,"Displacement face");
        int p=disp*176,first=info.getInt(p+12),firstTri=info.getInt(p+16),power=info.getInt(p+20);
        require(power>=2&&power<=4&&Short.toUnsignedInt(info.getShort(p+36))==face,"Displacement layout");
        int cells=1<<power,side=cells+1,num=side*side;
        require(first>=0&&(long)first+num<=verts.limit()/20&&firstTri>=0&&(long)firstTri+cells*cells*2<=tags.limit()/2,"Displacement ranges");
        int start=0;double best=Double.POSITIVE_INFINITY;
        for(int i=0;i<4;i++){
            double dist=0;
            for(int a=0;a<3;a++){double v=corners[i*3+a]-info.getFloat(p+a*4);dist+=v*v;}
            if(dist<best){best=dist;start=i;}
        }
        require(best<4,"Displacement start corner");
        float[] flat=new float[num*3],xyz=new float[num*3];
        int[] idx=new int[cells*cells*6];int used=0;
        for(int row=0;row<side;row++)for(int col=0;col<side;col++){
            float u=(float)col/cells,v=(float)row/cells;
            int i=row*side+col,off=(first+i)*20;
            float distance=verts.getFloat(off+12);
            for(int a=0;a<3;a++){
                float l=corners[start*3+a]*(1-v)+corners[((start+1)%4)*3+a]*v;
                float r=corners[((start+3)%4)*3+a]*(1-v)+corners[((start+2)%4)*3+a]*v;
                float base=l*(1-u)+r*u, value=base+distance*verts.getFloat(off+a*4);
                require(Float.isFinite(value)&&Math.abs(value)<=1e7f,"Displacement coordinate");
                flat[i*3+a]=base;xyz[i*3+a]=value;
            }
        }
        int tri=0;
        for(int row=0;row<cells;row++)for(int col=0;col<cells;col++){
            int a=row*side+col,b=a+side,c=a+1,d=b+1;
            int[] pair=(a&1)==0?new int[]{a,b,d,a,d,c}:new int[]{a,b,c,b,d,c};
            for(int j=0;j<2;j++,tri++){
                if((Short.toUnsignedInt(tags.getShort((firstTri+tri)*2))&32)!=0)continue;
                for(int k=0;k<3;k++)idx[used++]=pair[j*3+k];
            }
        }
        return new DispGrid(flat,xyz,Arrays.copyOf(idx,used));
    }

    // Diagnostic world triangulation including bounded displacement preview.
    public static float[] bspTriangles(byte[] data) throws IOException {
        return bspMesh(data,null).xyz;
    }
    static final class Mesh {
        final float[] xyz,uv,lightUV;
        final int dispFaces,skippedDisps;
        Mesh(float[] xyz,float[] uv){this(xyz,uv,new float[0]);}
        Mesh(float[] xyz,float[] uv,float[] lightUV){this(xyz,uv,lightUV,0,0);}
        Mesh(float[] xyz,float[] uv,float[] lightUV,int dispFaces,int skippedDisps){this.xyz=xyz;this.uv=uv;this.lightUV=lightUV;this.dispFaces=dispFaces;this.skippedDisps=skippedDisps;}
    }
    interface TextureLookup { int slot(int nameId); }
    interface LightTile { void uv(float[] xyz,int offset,ByteBuffer tex,int t,float[] dst); }
    interface LightLookup { LightTile face(ByteBuffer faces,int p,int flags); }
    static Mesh bspMesh(byte[] data,TextureLookup textures) throws IOException {return bspMesh(data,textures,null);}
    static Mesh bspMesh(byte[] data,TextureLookup textures,LightLookup lightmaps) throws IOException {return bspModelMesh(data,0,textures,lightmaps);}
    static Mesh bspModelMesh(byte[] data,int modelIndex,TextureLookup textures,LightLookup lightmaps) throws IOException {
        require(data.length >= 1036, "Cabeçalho BSP incompleto");
        ByteBuffer h = buffer(data);
        require(h.getInt(0) == 0x50534256, "Não é VBSP");
        require(h.getInt(4) >= 19 && h.getInt(4) <= 21, "Versão BSP não suportada");
        int faceVersion = h.getInt(8 + 7 * 16 + 8);
        require(faceVersion == 0 || faceVersion == 1, "Formato de faces não suportado");
        ByteBuffer vertices = lump(data, h, 3, 12);
        ByteBuffer edges = lump(data, h, 12, 4);
        ByteBuffer surf = lump(data, h, 13, 4);
        ByteBuffer faces = lump(data, h, 7, 56);
        ByteBuffer models = lump(data, h, 14, 48);
        ByteBuffer texinfo = lump(data, h, 6, 72);
        ByteBuffer texdata = textures==null?null:lump(data,h,2,32);
        require(models.remaining() >= 48, "Modelo do mundo ausente");
        require(modelIndex>=0&&modelIndex<models.remaining()/48, "Índice de submodelo inválido");
        int first = models.getInt(modelIndex*48+40), count = models.getInt(modelIndex*48+44);
        require(first >= 0 && count >= 0 && (long)first + count <= faces.remaining()/56,
                "Intervalo de faces inválido");
        int vertexCount = vertices.remaining()/12, edgeCount = edges.remaining()/4;
        final int maxFloats = 300000 * 9;
        float[] out = new float[4096], uv = textures==null?null:new float[4096], light=lightmaps==null?null:new float[4096];
        int used = 0;
        ByteBuffer di=null,dv=null,dt=null;
        try{di=lump(data,h,26,176);dv=lump(data,h,33,20);dt=lump(data,h,48,2);}catch(IOException ignored){}
        int dispFaces=0,skippedDisps=0;
        for (int f = first; f < first + count; f++) {
            int p = f * 56;
            int start = faces.getInt(p+4), n = faces.getShort(p+8);
            require(n >= 3 && n <= 1024 && start >= 0 &&
                    (long)start + n <= surf.remaining()/4, "Polígono inválido");
            int tex = faces.getShort(p+10), disp = faces.getShort(p+12);
            require(tex >= 0 && tex < texinfo.remaining()/72, "Texinfo inválido");
            // Skip non-rendered utility and sky faces.
            int flags = texinfo.getInt(tex*72+64);
            if ((flags & (0x2 | 0x4 | 0x80 | 0x100 | 0x200)) != 0) continue;
            int slot=0,tw=1,th=1;
            if(textures!=null){
                int td=texinfo.getInt(tex*72+68);
                if(td>=0&&td<texdata.remaining()/32){
                    int index=texdata.getInt(td*32+12);
                    tw=texdata.getInt(td*32+16);th=texdata.getInt(td*32+20);
                    if(tw>0&&th>0)slot=textures.slot(index);
                }
            }
            int[] ids = new int[n];
            int previous = -1, end = -1;
            for (int i = 0; i < n; i++) {
                int se = surf.getInt((start+i)*4);
                long index = Math.abs((long)se);
                require(index < edgeCount, "Surfedge inválido");
                int e = (int)index * 4;
                int a = Short.toUnsignedInt(edges.getShort(e + (se < 0 ? 2 : 0)));
                end = Short.toUnsignedInt(edges.getShort(e + (se < 0 ? 0 : 2)));
                require(a < vertexCount && end < vertexCount, "Índice de face inválido");
                require(i == 0 || previous == a, "Face descontínua");
                ids[i] = a;
                previous = end;
            }
            require(end == ids[0], "Face aberta");
            LightTile tile=lightmaps==null?null:lightmaps.face(faces,p,flags);
            DispGrid grid=null;
            if(disp>=0){
                if(n!=4||di==null||dv==null||dt==null){skippedDisps++;continue;}
                float[] corners=new float[12];
                for(int j=0;j<4;j++)for(int a=0;a<3;a++)corners[j*3+a]=vertices.getFloat(ids[j]*12+a*4);
                try{grid=displacement(corners,di,dv,dt,disp,f);dispFaces++;}catch(IOException e){skippedDisps++;continue;}
            }
            int extra = grid==null?(n-2)*9:grid.triangles.length*3;
            require(extra <= maxFloats-used, "Limite de triângulos");
            if (used+extra > out.length) {
                out=Arrays.copyOf(out,Math.min(maxFloats,Math.max(used+extra,out.length*2)));
                if(uv!=null)uv=Arrays.copyOf(uv,out.length);
                if(light!=null)light=Arrays.copyOf(light,out.length);
            }
            int vertexTotal=extra/3;
            for(int j=0;j<vertexTotal;j++){
                    int vertex=grid==null?ids[j%3==0?0:j/3+j%3]:grid.triangles[j];
                    int q=used;
                    for (int axis=0; axis<3; axis++) {
                        float value = grid==null?vertices.getFloat(vertex*12+axis*4):grid.xyz[vertex*3+axis];
                        require(Float.isFinite(value) && Math.abs(value)<=10000000f, "Coordenada inválida");
                        out[used++] = value;
                    }
                    float[] source=grid==null?out:grid.flat;int coord=grid==null?q:vertex*3;
                    if(tile!=null){
                        if(grid==null)tile.uv(out,q,texinfo,tex*72,light);
                        else {float[] t=new float[3];float[] base={source[coord],source[coord+1],source[coord+2]};tile.uv(base,0,texinfo,tex*72,t);System.arraycopy(t,0,light,q,3);}
                    }
                    if(uv!=null&&slot>0){
                        float u=texinfo.getFloat(tex*72+12),v=texinfo.getFloat(tex*72+28);
                        for(int a=0;a<3;a++){u+=source[coord+a]*texinfo.getFloat(tex*72+a*4);v+=source[coord+a]*texinfo.getFloat(tex*72+16+a*4);}
                        if(Float.isFinite(u)&&Float.isFinite(v)){uv[q]=u/tw;uv[q+1]=v/th;uv[q+2]=slot;}
                    }
            }
        }
        require(used > 0, "Nenhuma face visível");
        return new Mesh(Arrays.copyOf(out,used),uv==null?new float[0]:Arrays.copyOf(uv,used),light==null?new float[0]:Arrays.copyOf(light,used),dispFaces,skippedDisps);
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
