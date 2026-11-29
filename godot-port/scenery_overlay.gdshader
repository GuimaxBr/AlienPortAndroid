shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, shadows_disabled;
uniform sampler2D decal_tex : source_color,filter_linear_mipmap,repeat_enable;
void fragment(){
    vec4 t=texture(decal_tex,UV);
    ALBEDO=t.rgb;
    ALPHA=t.a;
    ROUGHNESS=1.0;
}
