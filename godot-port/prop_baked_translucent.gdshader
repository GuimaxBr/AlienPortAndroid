shader_type spatial;
render_mode unshaded,cull_disabled,shadows_disabled,blend_mix,depth_draw_never;
uniform sampler2D base_texture : source_color,filter_linear_mipmap,repeat_enable;
uniform sampler2D lighting_atlas : source_color,filter_nearest,repeat_disable;
uniform bool cutout=false;
uniform float cutoff=.5;
uniform float opacity=1.0;
uniform bool unlit=false;
uniform float overbright=2.0;
uniform sampler2D reflection_cube : source_color, filter_linear, repeat_disable;
uniform sampler2D reflection_mask : filter_linear_mipmap, repeat_enable;
uniform bool reflection_enabled=false;
uniform float reflection_side=32.0;
uniform vec3 reflection_tint=vec3(1.0);
uniform float reflection_contrast=0.0;
uniform float reflection_saturation=1.0;
uniform float reflection_fresnel=1.0;
uniform int reflection_mask_mode=0;
uniform sampler2D prop_normal : filter_linear_mipmap, repeat_enable;
uniform bool prop_bump=false;
uniform bool prop_ssbump=false;
uniform bool prop_selfillum=false;
uniform bool prop_phong=false;
uniform float phong_exponent=16.0;
uniform float phong_boost=1.0;
uniform bool phong_base_alpha=false;
uniform vec4 pulse_position_radius[2];
uniform vec4 pulse_color_energy[2];
varying vec3 prop_light;
varying vec3 world_point;
varying vec3 world_normal;
void vertex(){
    // UV2 is an exact compact vertex address, not a lightmap projection.
    // MultiMesh custom.r selects the original BSP placement's atlas rows.
    ivec2 address=ivec2(floor(UV2*2048.0+vec2(.5)));
    address.y+=int(floor(INSTANCE_CUSTOM.r+.5));
    prop_light=texelFetch(lighting_atlas,address,0).rgb;
    world_point=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
    world_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
// VTF cubemap face order: +X,-X,+Y,-Y,+Z,-Z in Source axes.
vec3 sample_source_cube(vec3 direction) {
    vec3 d=vec3(direction.x,-direction.z,direction.y);
    vec3 a=abs(d);
    float face=0.0;
    vec2 uv=vec2(0.0);
    if (a.x>=a.y && a.x>=a.z) {
        face=d.x>=0.0?0.0:1.0;
        uv=vec2(d.x>=0.0?-d.z:d.z,-d.y)/max(a.x,0.00001);
    } else if (a.y>=a.z) {
        face=d.y>=0.0?2.0:3.0;
        uv=vec2(d.x,d.y>=0.0?d.z:-d.z)/max(a.y,0.00001);
    } else {
        face=d.z>=0.0?4.0:5.0;
        uv=vec2(d.z>=0.0?d.x:-d.x,-d.y)/max(a.z,0.00001);
    }
    float tile=reflection_side+2.0;
    vec2 atlas_uv=(vec2(mod(face,3.0),floor(face/3.0))*tile+vec2(1.0)+(uv*0.5+0.5)*reflection_side)/vec2(tile*3.0,tile*2.0);
    return texture(reflection_cube,atlas_uv).rgb;
}
// Reconstruct the tangent frame from original positions and UVs, not
// the preview mesh's unavailable authored tangents.
vec3 surface_bump_normal(vec3 p,vec3 n,vec2 uv,vec3 bump) {
    vec3 dx=dFdx(p),dy=dFdy(p);
    vec2 ux=dFdx(uv),uy=dFdy(uv);
    float det=ux.x*uy.y-ux.y*uy.x;
    if (abs(det)<0.0000001) { return n; }
    vec3 t=(dx*uy.y-dy*ux.y)/det;
    vec3 b=(dy*ux.x-dx*uy.x)/det;
    t=normalize(t-n*dot(n,t));
    b=normalize(b-n*dot(n,b));
    return normalize(t*bump.x+b*bump.y+n*bump.z);
}
vec3 reflection_term(vec3 n,vec3 eye,vec2 uv,float base_alpha,float normal_alpha) {
    vec3 mask=vec3(1.0);
    if (reflection_mask_mode==1) { mask=vec3(1.0-base_alpha); }
    else if (reflection_mask_mode==2) { mask=vec3(normal_alpha); }
    else if (reflection_mask_mode==3) { mask=texture(reflection_mask,uv).rgb; }
    vec3 spec=sample_source_cube(reflect(-eye,n))*mask*reflection_tint;
    spec=mix(spec,spec*spec,reflection_contrast);
    spec=mix(vec3(dot(spec,vec3(0.299,0.587,0.114))),spec,reflection_saturation);
    float f=pow(1.0-clamp(dot(n,eye),0.0,1.0),5.0);
    return spec*mix(reflection_fresnel,1.0,f);
}
void fragment(){
    vec4 base=texture(base_texture,UV);
    if(cutout && base.a<cutoff){discard;}
    ALPHA=base.a*opacity;
    vec3 lit=base.rgb*(unlit?vec3(1.0):prop_light*overbright);
    if (prop_selfillum) { lit=mix(lit,base.rgb,base.a); }
    vec3 n=normalize(world_normal);
    vec4 bump=vec4(0.5,0.5,1.0,1.0);
    if (prop_bump) {
        bump=texture(prop_normal,UV);
        if (!prop_ssbump) { n=surface_bump_normal(world_point,n,UV,normalize(bump.rgb*2.0-1.0+vec3(0.0,0.0,0.00001))); }
    }
    vec3 eye=normalize(mat3(INV_VIEW_MATRIX)*VIEW);
    if (reflection_enabled) { lit+=reflection_term(n,eye,UV,base.a,bump.a); }
    // Preserve compiled vertex lighting; live local pulses provide additional
    // normal-dependent diffuse and masked Phong highlights.
    for (int i=0;i<2;i++) {
        float energy=pulse_color_energy[i].a;
        if (energy>0.001 && !unlit) {
            vec3 offset=pulse_position_radius[i].xyz-world_point;
            float dist=length(offset);
            vec3 l=offset/max(dist,0.001);
            float falloff=max(0.0,1.0-dist/max(pulse_position_radius[i].w,0.01));
            float ndl=max(dot(n,l),0.0);
            vec3 radiance=pulse_color_energy[i].rgb*energy*falloff*falloff;
            lit+=base.rgb*radiance*(0.2+0.8*ndl);
            if (prop_phong && ndl>0.0) {
                float spec_mask=phong_base_alpha?base.a:bump.a;
                float spec=pow(max(dot(reflect(-l,n),eye),0.0),phong_exponent)*phong_boost*spec_mask;
                lit+=radiance*spec;
            }
        }
    }
    ALBEDO=clamp(lit,vec3(0.0),vec3(1.0));
}
