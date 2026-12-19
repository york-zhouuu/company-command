shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D brick : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paint : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D decay : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool accumulated = false;
uniform bool bake_reference = false;
uniform sampler2D shape : filter_linear, repeat_disable;
uniform vec4 patch_box = vec4(0.,0.,1.,1.);
uniform sampler2D detail_patch : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float patch_strength = 0.;
uniform int part = 0;
varying vec3 point;
varying vec3 norm;

void vertex(){
    point = VERTEX;
    if (bake_reference) {
        UV = patch_box.xy + UV * patch_box.zw;
        point = vec3(UV.x*6.4-3.2,3.2-UV.y*3.2,.18);
    }
    norm = NORMAL;
}
float gray(vec3 c){return dot(c,vec3(0.28,0.57,0.15));}

void fragment(){
    vec3 n = normalize(norm);
    // Shared object-space grain. Broken faces do not carry UVs.
    vec3 plane = abs(n);
    bool side = plane.x > max(plane.y,plane.z);
    bool top = plane.y > max(plane.x,plane.z);
    vec2 s = side ? vec2(point.z,-point.y) : (top ? point.xz : vec2(point.x,-point.y));
    vec2 uv = part==0 ? UV*vec2(1.55,.775)+vec2(-.052,.065) : s/4.13 + vec2(.21,.84);
    vec2 rock_uv = s * 1.43 + 0.13;
    vec3 aggregate = texture(stone,rock_uv).rgb;
    vec2 rock_n = texture(stone_n,rock_uv).xy * 2. - 1.;
    vec2 rock_ar = texture(stone_arm,rock_uv).rg;
    vec3 tex = texture(brick,uv).rgb;
    vec2 ar = texture(brick_arm,uv).rg;
    vec2 detail = texture(brick_n,uv).xy*2.-1.;
    vec3 albedo = mix(tex,vec3(gray(tex)),.50)*vec3(.66,.69,.69);
    float grit = clamp(gray(aggregate)*9.2,.22,2.2);
    float occlusion = ar.x;
    if(part==0){
        vec3 age = texture(paint,UV).rgb;
        vec4 hit = texture(decay,UV);
        float contact = smoothstep(.17,.94,ar.x);
        albedo *= .25 + 1.09*age.r;
        albedo = mix(albedo,vec3(.050,.074,.065)*(.45+gray(tex)*3.4),age.g*(.47+.53*contact));
        vec3 lettering = UV.y<.65 ? vec3(.69,.63,.49) : vec3(.54,.37,.17);
        albedo = mix(albedo,lettering*(.56+1.45*gray(tex)),age.b*contact);
        albedo *= (1.-.51*exp(-max(point.y,0.)*5.6));
        float scar = hit.r;
        vec3 dust = mix(vec3(.24,.13,.085),vec3(.31,.27,.215),smoothstep(.05,.16,gray(aggregate)));
        albedo = mix(albedo, dust*grit,scar);
        albedo = mix(albedo,vec3(.018,.017,.015)*grit,hit.g*(1.-scar*.58));
        albedo *= (1.-hit.b*.92)*(1.-hit.a*.83);
        detail = mix(detail*1.09,rock_n*1.55,scar);
        occlusion = mix(ar.x,rock_ar.x,scar)*(1.-.41*hit.a);
        ar.y = mix(ar.y,rock_ar.y,scar);
        // The engine owns the aperture, normal field and position. Only tint affected UVs.
        if(accumulated){
            vec4 saved=texture(detail_patch,UV);
            // Soft shoulder for lime and clay in direct sunlight. Keep the surrounding brick unmodified.
            vec3 finish=saved.rgb/(vec3(1.)+saved.rgb*.87);
            finish*=mix(vec3(1.),vec3(.89,.80,.73),hit.r);
            albedo=mix(albedo,finish,saved.a*patch_strength);
        } else if(patch_strength>0.){
            vec2 q=(UV-patch_box.xy)/patch_box.zw;
            vec2 edge=min(q,1.-q);
            float border=smoothstep(.0,.045,min(edge.x,edge.y));
            float intensity=max(max(hit.r,hit.a),max(hit.g,hit.b*.62));
            float weight=patch_strength*border*smoothstep(.008,.39,intensity);
            vec3 generated=texture(detail_patch,q).rgb;
            albedo=mix(albedo,generated,weight);
        }
    } else {
        bool outer = abs(point.x)>3.19 || point.y>3.19;
        if(part==1 && outer){
            albedo *= mix(.84,1.17,grit*.5);
        } else {
            // Exposed mortar and crushed clay share aggregate but differ in pigment.
            vec3 pigment = part==1 ? vec3(.23,.132,.085) : mix(COLOR.rgb,vec3(gray(COLOR.rgb)),.35)*.61;
            albedo = pigment*grit*mix(.72,1.26,smoothstep(.06,.4,gray(tex)));
            if(part==1){albedo*= .79+.24*abs(point.z)*5.;}
            detail = rock_n*1.38;
            occlusion = rock_ar.x;
            ar.y = rock_ar.y;
        }
    }
    vec3 m = side ? vec3(0.,detail.y,detail.x) : (top ? vec3(detail.x,0.,-detail.y) : vec3(detail,0.));
    NORMAL = normalize(mat3(VIEW_MATRIX)*normalize(n+m-n*dot(n,m)));
    ALBEDO = albedo;
    AO = clamp(occlusion,.08,1.);
    AO_LIGHT_AFFECT = .66;
    ROUGHNESS = clamp(ar.y,.67,.97);
    SPECULAR = .25;
    if (bake_reference) {
        EMISSION=mix(albedo,vec3(.005),smoothstep(.4,.6,texture(shape,UV).r));
        ALBEDO=vec3(0.);
    }
}
