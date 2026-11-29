package br.guimax.alienport;

/** Clip-space planes derived from the OpenGL column-major projection-view matrix. */
final class ViewFrustum {
    private final float[] planes=new float[24];
    void update(float[] m){
        for(int i=0;i<6;i++){
            int axis=i/2,sign=(i%2==0?1:-1),p=i*4;
            for(int j=0;j<4;j++)planes[p+j]=m[j*4+3]+sign*m[j*4+axis];
            float len=(float)Math.sqrt(planes[p]*planes[p]+planes[p+1]*planes[p+1]+planes[p+2]*planes[p+2]);
            if(len>0)for(int j=0;j<4;j++)planes[p+j]/=len;
        }
    }
    boolean intersects(float x,float y,float z,float radius){
        for(int p=0;p<24;p+=4)
            if(planes[p]*x+planes[p+1]*y+planes[p+2]*z+planes[p+3]<-radius)return false;
        return true;
    }
}
