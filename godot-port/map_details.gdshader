shader_type spatial;
render_mode unshaded,cull_disabled,shadows_disabled;
uniform sampler2D detail_atlas : source_color,filter_linear_mipmap,repeat_disable;
uniform sampler2D detail_light : source_color,filter_nearest,repeat_disable;
uniform bool styled=false;
uniform float style_y=0.1;
void fragment(){
    vec4 tex=texture(detail_atlas,UV);
    ALBEDO=tex.rgb*(styled?texture(detail_light,vec2(UV2.x,style_y)).rgb:COLOR.rgb);
    ALPHA=tex.a*COLOR.a;
    ALPHA_SCISSOR_THRESHOLD=0.35;
}
