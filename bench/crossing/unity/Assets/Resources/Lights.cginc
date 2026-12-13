#include "UnityCG.cginc"
sampler2D _MainTex;
float _Kind;
struct app {float4 pos:POSITION; float3 normal:NORMAL; float4 color:COLOR; float2 uv:TEXCOORD0; UNITY_VERTEX_INPUT_INSTANCE_ID };
struct vary {float4 pos:SV_POSITION;float2 uv:TEXCOORD0;float3 world:TEXCOORD1;float3 norm:TEXCOORD2;float3 rgb:TEXCOORD3;float4 proj:TEXCOORD4;};
vary vert(app a) {
    UNITY_SETUP_INSTANCE_ID(a);
    vary v;
    v.pos=UnityObjectToClipPos(a.pos); v.uv=a.uv; v.world=mul(unity_ObjectToWorld,a.pos).xyz;
    v.norm=UnityObjectToWorldNormal(a.normal);v.rgb=a.color.rgb;v.proj=ComputeGrabScreenPos(v.pos);
    return v;
}
float3 lamp(float3 pos,float3 n,float3 eye,float3 c,float3 p,float3 col,float spec,float range) {
    float3 d=p-pos;
    float falloff=pow(saturate(1-length(d)/range),2);
    float3 l=normalize(d);
    float highlight=pow(saturate(dot(n,normalize(l+eye))),spec);
    return col*falloff*(c*saturate(dot(l,n))*3+highlight*.46);
}
float4 _Beam;
float3 lit(float3 p,float3 n,float3 eye,float3 c,float spec) {
    return c*.76
        +lamp(p,n,eye,c,float3(-16,4.5,15),float3(.62,.82,1)*1.12,spec,15)
        +lamp(p,n,eye,c,float3(16,4.5,15),float3(1,.77,.58)*1.12,spec,15)
        +lamp(p,n,eye,c,float3(-16,4.5,-15),float3(1,.76,.49)*1.12,spec,15)
        +lamp(p,n,eye,c,float3(16,4.5,-15),float3(.56,.74,1)*1.12,spec,15)
        +lamp(p,n,eye,c,float3(-4,4.5,5),float3(.44,.64,1)*1.12,spec,15)
        +lamp(p,n,eye,c,float3(4,4.5,-5),float3(1,.77,.63)*1.12,spec,15)
        +lamp(p,n,eye,c,_Beam.xyz,float3(.62,.83,1)*1.48,spec,8)
        +lamp(p,n,eye,c,_Beam.xyz*float3(-1,1,-1),float3(.62,.83,1)*1.48,spec,8);
}
