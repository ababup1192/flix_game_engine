Shader "Crossing/Bloom" {
Properties { _MainTex ("Source",2D)="black"{} _Light ("Glow",2D)="black"{} }
SubShader {
Cull Off ZWrite Off ZTest Always
CGINCLUDE
#include "UnityCG.cginc"
sampler2D _MainTex, _Light;
float4 _Axis;
half _Strength;
half4 bright(v2f_img v):SV_Target {
    half3 c=tex2D(_MainTex,v.uv).rgb;
    return half4(c*smoothstep(.15,.88,max(c.x,max(c.y,c.z))),1);
}
half4 blur(v2f_img v):SV_Target {
    float2 d=_Axis.xy;
    return tex2D(_MainTex,v.uv)*.23+(tex2D(_MainTex,v.uv+d*1.385)+tex2D(_MainTex,v.uv-d*1.385))*.315
        +(tex2D(_MainTex,v.uv+d*3.23)+tex2D(_MainTex,v.uv-d*3.23))*.07;
}
half4 finish(v2f_img v):SV_Target {
    float3 c=tex2D(_MainTex,v.uv).rgb+_Strength*tex2D(_Light,v.uv).rgb;
    float2 p=v.uv-.5;
    c*=1.18-.71*dot(p,p);
    return half4(saturate(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14)),1);
}
ENDCG
Pass {
CGPROGRAM
#pragma vertex vert_img
#pragma fragment bright
ENDCG
}
Pass {
CGPROGRAM
#pragma vertex vert_img
#pragma fragment blur
ENDCG
}
Pass {
CGPROGRAM
#pragma vertex vert_img
#pragma fragment finish
ENDCG
}
}}
