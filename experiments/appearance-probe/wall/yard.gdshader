shader_type spatial;
uniform sampler2D grit : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grit_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grit_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D chips : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D contact : filter_linear_mipmap, repeat_disable;
uniform float damage;
varying vec3 point;

void vertex(){
    point = VERTEX;
}
void fragment(){
    vec2 p = point.xz;
    vec2 uv = p/3.2;
    vec3 surface = texture(grit,uv).rgb;
    vec3 dust = texture(chips,p*.83).rgb;
    vec3 variation = texture(grit,mat2(vec2(.75,-.66),vec2(.66,.75))*p*.107).rgb;
    float f = length(p*vec2(.52,.88));
    float verge = length(vec2(max(abs(p.x)-3.18,0.),max(abs(p.y)-.18,0.)));
    float trail = length((p-vec2(.39,.1))*vec2(.93-damage*.47,.92));
    float pile = exp(-trail*1.25)*damage;
    float shade = texture(contact,p/16.+.5).r;
    vec3 gray = vec3(dot(surface,vec3(.24,.60,.16)));
    vec3 ground = mix(surface,gray,.79) * mix(vec3(.21,.23,.25),vec3(.58,.57,.56),variation);
    ground = mix(ground,dust*vec3(.74,.44,.31),clamp(2.1*pile+.29*exp(-verge*3.),0.,.86));
    ground *= 1.-.64*exp(-verge*4.);
    ground *= 1.-.72*shade;
    vec2 ar = texture(grit_arm,uv).rg;
    NORMAL_MAP = pow(texture(grit_n,uv).xyz,vec3(2.2));
    NORMAL_MAP_DEPTH = 1.25;
    AO = ar.x;
    SPECULAR = .15;
    ROUGHNESS = max(.8,ar.y);
    float farfade = smoothstep(2.1,9.,f);
    ALBEDO = ground*(1.-farfade);
    EMISSION = vec3(.0222,.0284,.0356)*farfade;
}
