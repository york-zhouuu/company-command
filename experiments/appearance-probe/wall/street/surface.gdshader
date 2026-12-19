shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D grain : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dust : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D brick : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D substrate : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D patch1 : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D patch2 : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D patch3 : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform int stage=0;
uniform bool hero=false;
uniform bool white=false;
uniform bool matte=false;
uniform float clock=0.;
varying vec3 p;
varying flat int part;
varying vec3 n;
void vertex(){
    p=VERTEX;
    part=int(round(COLOR.a*255.));
    n=NORMAL;
}
float lum(vec3 a){return dot(a,vec3(.32,.53,.15));}
float hash(vec2 x){return fract(sin(dot(x,vec2(13.293,92.684)))*4857.785);}
vec3 blend_patch(vec3 a,vec4 b,float k){
    return mix(a,b.rgb,b.a*k);
}
void fragment(){
    vec3 N=normalize(n);
    bool side=abs(N.x)>max(abs(N.y),abs(N.z));
    bool up=abs(N.y)>max(abs(N.x),abs(N.z));
    vec2 uv=side?vec2(p.z,-p.y):(up?p.xz:vec2(p.x,-p.y));
    vec2 g=uv*.68;
    float grit=clamp(lum(texture(grain,g).rgb)*8.3,.41,1.68);
    float soil=clamp(lum(texture(dust,uv/3.9).rgb)*5.,.25,1.75);
    float mottle=lum(texture(dust,uv*.09).rgb);
    float wet=stage==3?1.:0.;
    vec3 col=pow(COLOR.rgb,vec3(2.2));
    float bump=.28;
    float spec=.21;
    float rough=.83;
    float charred=0.;
    if(hero && stage>=2){
        charred=(1.-smoothstep(.48,3.44,abs(p.x-.16+.38*(grit-1.))))*smoothstep(0.,2.3,p.y+1.)*(1.-smoothstep(.8,3.,p.z));
    }
    if(part==1 || part==3){
        float h=part==1?p.y:6.4+(.31-p.z)/.905;
        vec2 at=vec2(p.x+3.2,h);
        vec2 surface=vec2(at.x,10.8-at.y)/10.8;
        vec3 s=texture(substrate,surface).rgb;
        vec2 q=vec2(at.x,7.68-h)/7.68;
        vec2 r=q+vec2(0,1.60/7.68);
        // Old contributions weather across later stages. Only material colour is writable.
        if(stage>=1)s=blend_patch(s,texture(patch1,q),stage==1?.95:.21);
        if(stage>=2)s=blend_patch(s,texture(patch2,r),stage==2?.96:.52);
        if(stage==3)s=blend_patch(s,texture(patch3,q),.90);
        if(part==3){
            col*=mix(vec3(1.),s/vec3(.28,.080,.039),.63);
            col*=.69+.27*grit;
            col*=1.-.86*charred;
            col*=.45+.49*smoothstep(.0,.055,mod(h-6.4,.305));
            col*=.54+.46*smoothstep(.008,.04,abs(mod(p.x-2.1,.20)-.1));
        }else{
            col=s*(.60+.4*grit);
            col*=.84+.16*clamp(soil,.52,1.42);
            col*=.65+.35*smoothstep(0.,.83,p.y);
            bump=.38;
        }
    }else if(part==4){
        col*=.72+lum(texture(dust,vec2(uv.x*2.25,uv.y*.22)).rgb)*1.4;
        col*=1.-.82*charred;
        bump=.13;
    }else if(part==5){
        col*=1.45+(.25+sin(uv.x*8.+uv.y*4.))*.23;
        rough=.16;spec=.64;bump=.015;
    }else if(part==6){
        float strip=step(.66,fract(uv.x*6.));
        float dotty=smoothstep(.18,.08,length(fract(uv*vec2(6.,4.))-.5));
        col*=vec3(.82,.91,.87)*(.96-.21*strip-.35*dotty)*(.81+.19*grit);
        col*=1.-.89*charred;
        if(hero && stage>0 && p.z< -3.35 && p.z> -4. && !side && p.x<2.79){
            vec2 q=vec2(p.x+3.2,7.68-p.y)/7.68;
            col=blend_patch(col,texture(patch1,q),stage==1?.56:.14);
            if(stage>=2)col=blend_patch(col,texture(patch2,q+vec2(0,1.6/7.68)),stage==2?.83:.50);
            if(stage==3)col=blend_patch(col,texture(patch3,q),.74);
        }
    }else if(part==7){
        vec2 u=p.xz;
        col*=clamp(.39+.36*soil+.23*grit,.27,1.33);
        col*=.80+.61*mottle;
        float lane=abs(p.z-7.8);
        float track=abs(sin(lane*1.4));
        col*=.80+.22*track;
        float pool=smoothstep(.252,.34,mottle*.72+.32*lum(texture(dust,u*vec2(.14,.42)).rgb)+.017*grit);
        float border=smoothstep(3.77,4.48,lane);
        col*=1.-.35*border;
        float gloss=wet*max(pool,border);
        col*=1.-.43*wet;
        float ripples=sin(uv.x*108.4+uv.y*42.)*sin(uv.y*91.9+clock*3.);
        col+=vec3(.039,.057,.078)*gloss*(.89+.08*ripples);
        bump=.63-gloss*.57;
        rough=.91-wet*.37-gloss*.45;
        spec=.14+.63*gloss;
    }else if(part==8 || part==11){
        col*=mix(.62+.34*grit,.31+soil*.61,part==8?.29:.88);
        col*=.61+mottle*1.34;
        float impact=exp(-length(p.xz*vec2(.59,.81)));
        if(stage>0)col=mix(col,vec3(.18,.125,.077)*grit,impact);
        col*=1.-.55*wet;
        rough=.87-.49*wet;
        bump=.53;
    }else if(part==10){
        col*=.54+soil*.27;
        bump=.02;
        EMISSION=col*.18;
    }else if(part==14){
        col*=.38+texture(brick,uv/4.).rgb*.91;
    }else{
        col*=.45+.45*grit;
        col*=.77+1.03*mottle;
        col*=1.-charred*(part==2?.69:.59);
        if(part==2)bump=.92;
    }
    if(part!=7 && part!=8 && part!=11){
        col*=1.-wet*(up?.37:.13);
        rough=mix(rough,up?.27:.52,wet*.82);
    }
    vec2 grainXY=texture(grain_n,g).xy*2.-1.;
    vec3 m=side?vec3(0.,grainXY.y,grainXY.x):(up?vec3(grainXY.x,0.,-grainXY.y):vec3(grainXY,0.));
    NORMAL=normalize(mat3(VIEW_MATRIX)*normalize(N+(m-N*dot(N,m))*bump));
    col=mix(col,vec3(lum(col)),.23);
    col*=hero?.80:.63;
    if(hero && p.z<-.2 && p.z> -6. && p.y<6.1)col*=.58;
    ALBEDO=max(col,vec3(.001));
    ROUGHNESS=rough;
    SPECULAR=spec;
    if(white){
        ALBEDO=vec3(.36,.38,.38)*mix(.62,1.,smoothstep(-2.4,.0,p.z));
        NORMAL=normalize(mat3(VIEW_MATRIX)*N);
        ROUGHNESS=.94;
        SPECULAR=.16;
    }
    if(matte){
        ALBEDO=vec3(0.);
        EMISSION=vec3(hero?1.:0.);
    }
}
