shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler3D flow : filter_linear,repeat_enable;
uniform sampler2D dust : filter_linear_mipmap,repeat_disable;
uniform sampler2D cross_dust : filter_linear_mipmap,repeat_disable;
uniform sampler2D jet : filter_linear_mipmap,repeat_disable;
uniform sampler2D ember : filter_linear_mipmap,repeat_disable;
uniform sampler2D depth_map : hint_depth_texture,repeat_disable,filter_nearest;
uniform bool learned;
uniform float age;
uniform vec4 nearby_flash;
uniform float variant;
uniform vec3 half_size;
uniform float dust_scale;
uniform float cut_y;
varying vec3 entrance;
void vertex(){
    entrance=VERTEX;
}
float random_pixel(vec2 p){
    return fract(52.982*fract(dot(p,vec2(.06711056,.00583715))));
}
float luma(vec3 c){return dot(c,vec3(.32,.57,.11));}
mat2 turn(float a){return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));}
void fragment(){
    // The experiment uses orthographic cameras. Integrate only in front of opaque geometry.
    float depth=textureLod(depth_map,SCREEN_UV,0.).r;
    vec4 wall=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
    float gap=VERTEX.z-wall.z/wall.w;
    vec3 ray=-INV_VIEW_MATRIX[2].xyz/half_size;
    vec3 farp=(sign(ray+.000001)-entrance)/(ray+vec3(.000001));
    float end=min(gap,min(min(farp.x,farp.y),farp.z));
    if(end<.001)discard;
    float t=age;
    float pulse=1.-smoothstep(.025,.26,t);
    float burst=1.-smoothstep(.09,.44,t);
    float opacity=(.85+.15*smoothstep(0.,.18,t))*(1.-smoothstep(.38,2.76,t));
    float curl=.060+.088*smoothstep(.0,.97,t);
    vec3 wind=vec3(.21,-.16,.14)*t;
    vec3 seed=vec3(.159,.73,.326)*variant;
    mat2 tilt=turn(variant*.65+.12*t);
    mat2 twist=turn(-variant*1.42);
    float step_len=end/42.;
    float jitter=random_pixel(floor(FRAGCOORD.xy));
    vec3 delta=ray*step_len;
    vec3 pos=entrance+delta*(.35+.30*jitter);
    float transmit=1.;
    vec3 light=vec3(0.);
    for(int k=0;k<42;k++){
        vec3 p=pos;
        pos+=delta;
        if(dot(p,p)>1.3 || p.y<cut_y)continue;
        // A persistent, seeded 3-D flow advects each lobe through the volume.
        vec4 f=textureLod(flow,p*.48+seed+wind*.48,0.);
        vec3 q=p+curl*(f.rgb-.5)*2.;
        q.x+=.085*sin(4.*p.y+variant-t)*p.z;
        q.y-=.1*(p.z*p.z+p.x*p.x)*sin(2.*t+variant);
        vec4 fine=textureLod(flow,q*1.52+seed.yzx+wind,0.);
        float grain=.64*f.a+.36*fine.a;
        float r=length(q);
        float rim=1.-smoothstep(.70,1.0,length(p));
        float value=grain;
        float edge=.62+.67*(f.g-.5)+.24*(fine.r-.5);
        float d=smoothstep(-.13,.135,edge-r)*(.28+.83*grain);
        float heat=(1.-smoothstep(.16,.58+.15*f.b,r+.35*(grain-.5)))*(.55+1.4*grain);
        float spike=pow(max(0.,f.r*.65+fine.b*.35),3.)*(1.-smoothstep(.5,.96,r));
        if(learned){
            // Two perpendicular cross-sections control density, a third adds early ejecta.
            vec2 uv=.5+tilt*vec2(q.x,-q.y)*dust_scale;
            vec2 side=.5+twist*vec2(q.z,-q.y)*.43;
            float a=textureLod(dust,uv,0.75).r;
            float b=textureLod(cross_dust,side,1.1).r;
            float m=sqrt(max(0.,a*b));
            float vol=smoothstep(.09,.72,m)*(.52+.42*grain);
            d=mix(d,vol,.85);
            value=clamp(.65*a+.38*b+.33*(grain-.5),0.,1.);
            if(burst>.0){
                vec2 hot=.5+twist*vec2(q.x,-q.y)*.49;
                spike=mix(spike,textureLod(jet,hot,.6).r*(1.-smoothstep(.1,.55,abs(q.z))),.78);
                vec3 fire=textureLod(ember,hot,0.6).rgb;
                heat=mix(heat,(fire.r*.52+luma(fire)*.97)*(1.-smoothstep(.1,.7,abs(q.z))),.84);
            }
        }
        d=(d*(1.-.4*burst)+spike*burst*.87)*rim;
        float hot=pulse*heat*rim;
        float density=(d*opacity*5.9+hot*6.6)*smoothstep(0.,.08,p.y-cut_y);
        float absorb=1.-exp(-density*length(delta));
        float sunlight=clamp(.39+.4*q.y+.16*q.x+.84*(value-.47)+.23*(fine.g-.5),0.,1.);
        vec3 shade=mix(vec3(.039,.032,.029),vec3(.56,.47,.387),sunlight*sunlight);
        shade*=1.-.58*burst;
        shade*=.57+.51*smoothstep(-.3,.72,p.y+.32*p.x+.74*(value-.35));
        shade+=vec3(.48,.165,.036)*pulse*(1.-smoothstep(.0,.85,r));
        vec3 glow=vec3(4.9,1.35,.12)*hot*hot+vec3(1.75,1.98,1.26)*pow(max(hot,0.),5.);
        if(nearby_flash.w>0.){
            vec3 delta_lamp=p*half_size-nearby_flash.xyz;
            glow+=vec3(3.1,.82,.12)*nearby_flash.w*exp(-1.42*dot(delta_lamp,delta_lamp));
        }
        light+=(shade+glow)*transmit*absorb;
        transmit*=1.-absorb;
        if(transmit<.012)break;
    }
    ALPHA=1.-transmit;
    ALBEDO=light/max(.0001,1.-transmit);
}
