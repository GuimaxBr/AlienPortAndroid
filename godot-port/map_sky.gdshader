shader_type sky;
uniform sampler2D front_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D back_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D left_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D right_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D up_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D down_tex : source_color, filter_linear, repeat_disable;
void sky(){
    vec3 d=EYEDIR;
    vec3 a=abs(d);
    vec2 uv;
    if(a.x>=a.y && a.x>=a.z){
        uv=vec2(d.x>0.0 ? d.z : -d.z,-d.y)/a.x*0.5+0.5;
        COLOR=d.x>0.0?texture(front_tex,uv).rgb:texture(back_tex,uv).rgb;
    }else if(a.z>=a.y){
        uv=vec2(d.z>0.0 ? -d.x : d.x,-d.y)/a.z*0.5+0.5;
        COLOR=d.z>0.0?texture(right_tex,uv).rgb:texture(left_tex,uv).rgb;
    }else{
        uv=vec2(d.x,d.y>0.0 ? d.z : -d.z)/a.y*0.5+0.5;
        COLOR=d.y>0.0?texture(up_tex,uv).rgb:texture(down_tex,uv).rgb;
    }
}
