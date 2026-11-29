shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_add, depth_draw_never;
uniform sampler2D base_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D terrain_base2 : source_color, filter_linear_mipmap, repeat_enable;
uniform bool terrain_blend = false;
uniform sampler2D irradiance : source_color, filter_linear, repeat_disable;
uniform sampler2D directional_atlas : source_color, filter_linear, repeat_disable;
uniform sampler2D bump_texture : filter_linear_mipmap, repeat_enable;
uniform sampler2D bump_texture2 : filter_linear_mipmap, repeat_enable;
uniform bool directional_enabled = false;
uniform bool bump_blend = false;
uniform bool bump_ssbump = false;
uniform vec2 directional_size = vec2(1.0);
uniform sampler2D reflection_cube : source_color, filter_linear, repeat_disable;
uniform sampler2D reflection_mask : filter_linear_mipmap, repeat_enable;
uniform bool reflection_enabled=false;
uniform float reflection_side=32.0;
uniform vec3 reflection_tint=vec3(1.0);
uniform float reflection_contrast=0.0;
uniform float reflection_saturation=1.0;
uniform float reflection_fresnel=1.0;
uniform int reflection_mask_mode=0;
uniform sampler2D detail_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 base_tint : source_color = vec4(1.0);
uniform float exposure : hint_range(0.25, 4.0) = 1.0;
uniform bool cutout = false;
uniform float cutoff : hint_range(0, 1) = 0.5;
uniform bool self_illum = false;
uniform bool use_detail = false;
uniform float detail_scale = 4.0;
uniform float detail_factor : hint_range(0, 1) = 1.0;
uniform float opacity : hint_range(0, 1) = 1.0;
uniform vec4 pulse_position_radius[2];
uniform vec4 pulse_color_energy[2];
uniform sampler2D projection_cookie : source_color, filter_linear, repeat_disable;
uniform sampler2D projection_depth : filter_nearest, repeat_disable;
uniform vec4 projector_position_far[2];
uniform vec4 projector_direction_near[2];
uniform vec4 projector_right_tan[2];
uniform vec4 projector_up_shadow[2];
uniform vec4 projector_color_energy[2];
varying vec3 world_point;
varying vec3 world_normal;
void vertex() {
    world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
// Three Source bump basis planes share the original world lightmap UV2.
vec3 directional_irradiance(vec3 flat_light,vec2 light_uv,vec2 tex_uv,float blend_alpha,bool srgb) {
    vec2 pixel=light_uv*2048.0;
    if (!directional_enabled || any(lessThan(pixel,vec2(0.5))) || any(greaterThan(pixel,directional_size-vec2(0.5)))) {
        return flat_light;
    }
    vec2 coord=pixel/(directional_size*2.0);
    vec4 first=texture(directional_atlas,coord);
    if (first.a<0.99) { return flat_light; }
    vec3 second=texture(directional_atlas,coord+vec2(0.5,0.0)).rgb;
    vec3 third=texture(directional_atlas,coord+vec2(0.0,0.5)).rgb;
    vec3 bump=texture(bump_texture,tex_uv).rgb;
    if (bump_blend) { bump=mix(bump,texture(bump_texture2,tex_uv).rgb,blend_alpha); }
    vec3 weights=bump;
    if (!bump_ssbump) {
        vec3 n=bump*2.0-1.0;
        n=normalize(n+vec3(0.0,0.0,0.00001));
        weights=max(vec3(dot(n,vec3(0.81649658,0.0,0.57735027)),
                         dot(n,vec3(-0.40824829,0.70710678,0.57735027)),
                         dot(n,vec3(-0.40824829,-0.70710678,0.57735027))),vec3(0.0));
        weights*=weights;
        weights/=max(dot(weights,vec3(1.0)),0.00001);
    }
    // Compatibility uses display-space samples; combine the three planes in
    // approximately linear space, retaining the existing RGBExp32 conversion.
    if (srgb) {
        vec3 linear_light=weights.x*pow(first.rgb,vec3(2.2))+weights.y*pow(second,vec3(2.2))+weights.z*pow(third,vec3(2.2));
        return pow(max(linear_light,vec3(0.0)),vec3(1.0/2.2));
    }
    return weights.x*first.rgb+weights.y*second+weights.z*third;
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
void fragment() {
    vec4 sample_base = texture(base_texture, UV) * base_tint;
    if (cutout && sample_base.a < cutoff) { discard; }
    vec3 base = sample_base.rgb;
    if (terrain_blend) { base = mix(base, texture(terrain_base2, UV).rgb, COLOR.a); }
    if (use_detail) {
        base *= mix(vec3(1.0), texture(detail_texture, UV * detail_scale).rgb * 2.0, detail_factor);
    }
    vec3 baked = directional_irradiance(texture(irradiance, UV2).rgb,UV2,UV,COLOR.a,OUTPUT_IS_SRGB);
    vec3 lit = base * baked * exposure;
    if (self_illum) { lit = mix(lit, base, sample_base.a); }
    vec3 shading_normal=normalize(world_normal);
    if (reflection_enabled || directional_enabled) {
        vec4 bump=vec4(0.5,0.5,1.0,1.0);
        if (directional_enabled) {
            bump=texture(bump_texture,UV);
            if (bump_blend) { bump=mix(bump,texture(bump_texture2,UV),COLOR.a); }
            if (!bump_ssbump) { shading_normal=surface_bump_normal(world_point,shading_normal,UV,normalize(bump.rgb*2.0-1.0+vec3(0.0,0.0,0.00001))); }
        }
        if (reflection_enabled) { lit+=reflection_term(shading_normal,normalize(mat3(INV_VIEW_MATRIX)*VIEW),UV,sample_base.a,bump.a); }
    }
    for (int i = 0; i < 2; i++) {
        float energy = pulse_color_energy[i].a;
        if (energy > 0.001) {
            vec3 offset = pulse_position_radius[i].xyz - world_point;
            float radius = max(0.01, pulse_position_radius[i].w);
            float dist = length(offset);
            float attenuation = max(0.0, 1.0 - dist / radius);
            float diffuse = max(0.0, dot(shading_normal, offset / max(dist, 0.001)));
            lit += base * pulse_color_energy[i].rgb * energy * attenuation * attenuation * (0.2 + 0.8 * diffuse);
        }
    }
    for (int i=0; i<2; i++) {
        float strength=projector_color_energy[i].a;
        if (strength>0.001) {
            vec3 delta=world_point-projector_position_far[i].xyz;
            float z=dot(delta,projector_direction_near[i].xyz);
            float far_z=projector_position_far[i].w;
            if (z>projector_direction_near[i].w && z<far_z) {
                vec2 uv=vec2(dot(delta,projector_right_tan[i].xyz),-dot(delta,projector_up_shadow[i].xyz))/(2.0*z*projector_right_tan[i].w)+vec2(0.5);
                if (all(greaterThanEqual(uv,vec2(0.0))) && all(lessThanEqual(uv,vec2(1.0)))) {
                    vec2 depth_uv=(vec2(clamp(uv.x,0.0078125,0.9921875)+float(i),clamp(uv.y,0.0078125,0.9921875)))*vec2(0.5,1.0);
                    vec2 enc=texture(projection_depth,depth_uv).rg;
                    float nearest=(enc.r*255.0*256.0+enc.g*255.0)/65535.0*far_z;
                    float visibility=projector_up_shadow[i].w<0.5?1.0:1.0-smoothstep(nearest+0.08,nearest+0.28,z);
                    vec4 cookie=texture(projection_cookie,uv);
                    float diffuse=max(0.0,dot(shading_normal,-normalize(delta)));
                    float falloff=1.0-z/far_z;
                    lit+=base*cookie.rgb*cookie.a*projector_color_energy[i].rgb*strength*visibility*diffuse*falloff*falloff;
                }
            }
        }
    }
    ALBEDO = clamp(lit, vec3(0.0), vec3(1.0));
    ALPHA = sample_base.a * opacity;
}
