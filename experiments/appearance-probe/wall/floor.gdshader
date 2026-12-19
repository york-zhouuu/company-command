shader_type spatial;
render_mode unshaded;
uniform sampler2D mask : filter_linear_mipmap,repeat_disable;
varying vec3 where;
void vertex(){
    where = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}
float hash21(vec2 st){
    return fract(52.982*fract(dot(st,vec2(0.06711056,0.00583715))));
}
void fragment(){
    vec2 pos=where.xz;
    vec2 coords=pos/16.+.5;
    float shadow=texture(mask,coords).r;
    float fog=1.-smoothstep(2.,12.,length(pos));
    float grit=(hash21(floor(pos*110.))-.5)*.006;
    float baseline=exp(-pow(max(abs(pos.x)-3.21,0.)*7.,2.)-pow(abs(pos.y)*4.7,2.));
    vec3 low=vec3(.019,.028,.038);
    vec3 high=vec3(.106,.134,.155)+grit;
    ALBEDO=mix(low,high,.27+.73*fog)*(1.-.68*shadow)*(1.-.58*baseline);
}
