package br.guimax.alienport;

import android.content.Context;
import android.graphics.*;
import android.view.*;

/** One-pointer analog stick. Releases on pointer loss, cancel and detach. */
final class TouchStick extends View {
    interface Listener {void steer(float forward,float right);}
    private final Listener listener;
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private int pointer=-1;
    private float x,y;
    TouchStick(Context context,Listener listener){
        super(context);this.listener=listener;setContentDescription("Joystick de movimento");
        setFocusable(true);setClickable(true);
    }
    private float radius(){return Math.max(1,Math.min(getWidth(),getHeight())*.34f);}
    private void update(float px,float py){
        x=(px-getWidth()*.5f)/radius();y=(py-getHeight()*.5f)/radius();
        float len=(float)Math.hypot(x,y);if(len>1){x/=len;y/=len;}
        listener.steer(-y,x);invalidate();
    }
    void release(){pointer=-1;x=y=0;listener.steer(0,0);invalidate();}
    @Override protected void onDraw(Canvas c){
        float cx=getWidth()*.5f,cy=getHeight()*.5f,r=radius();
        paint.setColor(0x66303b45);paint.setStyle(Paint.Style.FILL);c.drawCircle(cx,cy,r*1.25f,paint);
        paint.setColor(0x99cddce5);paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(2*getResources().getDisplayMetrics().density);c.drawCircle(cx,cy,r,paint);
        paint.setStyle(Paint.Style.FILL);paint.setColor(0xccd9e7ed);c.drawCircle(cx+x*r,cy+y*r,r*.34f,paint);
    }
    @Override public boolean onTouchEvent(MotionEvent e){
        int action=e.getActionMasked();
        if(action==MotionEvent.ACTION_DOWN){
            pointer=e.getPointerId(0);getParent().requestDisallowInterceptTouchEvent(true);update(e.getX(),e.getY());return true;
        }
        if(action==MotionEvent.ACTION_MOVE){
            int index=e.findPointerIndex(pointer);if(index>=0)update(e.getX(index),e.getY(index));else release();return true;
        }
        if(action==MotionEvent.ACTION_UP||action==MotionEvent.ACTION_CANCEL||(action==MotionEvent.ACTION_POINTER_UP&&e.getPointerId(e.getActionIndex())==pointer)){
            release();getParent().requestDisallowInterceptTouchEvent(false);return true;
        }
        return true;
    }
    @Override protected void onDetachedFromWindow(){release();super.onDetachedFromWindow();}
}
