#include "UnityCG.cginc"
sampler2D _MainTex;
float _Kind;
struct app {float4 pos:POSITION; float3 normal:NORMAL; float4 color:COLOR; float2 uv:TEXCOORD0;};
struct vary {float4 pos:SV_POSITION;float2 uv:TEXCOORD0;float3 world:TEXCOORD1;float3 norm:TEXCOORD2;float3 rgb:TEXCOORD3;float4 proj:TEXCOORD4;};
vary vert(app a) {
    vary v;
    v.pos=UnityObjectToClipPos(a.pos); v.uv=a.uv; v.world=mul(unity_ObjectToWorld,a.pos).xyz;
    v.norm=UnityObjectToWorldNormal(a.normal);v.rgb=a.color.rgb;v.proj=ComputeGrabScreenPos(v.pos);
    return v;
}
float3 lamp(float3 pos,float3 n,float3 eye,float3 c,float3 p,float3 col,float spec) {
    float3 d=p-pos;
    float falloff=pow(saturate(1-length(d)/8),2);
    float3 l=normalize(d);
    float highlight=pow(saturate(dot(n,normalize(l+eye))),spec);
    return col*falloff*(c*saturate(dot(l,n))*3+highlight*.46);
}
float3 lit(float3 p,float3 n,float3 eye,float3 c,float spec) {
    return c*.62
        +lamp(p,n,eye,c,float3(-4.4,2.65,6.5),float3(.05,.79,1)*2.5,spec)
        +lamp(p,n,eye,c,float3(4.3,2.8,8),float3(1,.055,.18)*2.8,spec)
        +lamp(p,n,eye,c,float3(-4.3,2.8,14),float3(1,.27,.04)*2.2,spec)
        +lamp(p,n,eye,c,float3(4.1,2.5,16),float3(.04,.5,1)*2.7,spec)
        +lamp(p,n,eye,c,float3(-5.4,2.8,.8),float3(.05,.66,1)*1.8,spec)
        +lamp(p,n,eye,c,float3(5.4,2.18,1.1),float3(1,.26,.04)*2.2,spec)
        +lamp(p,n,eye,c,float3(0,5.1,24),float3(.13,.65,1)*2,spec);
}
