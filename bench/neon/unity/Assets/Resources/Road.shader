Shader "Kirisame/Road" {
Properties { _MainTex ("Wet",2D)="white"{} }
SubShader {
Tags { "Queue"="Transparent" }
GrabPass { "_MirrorTex" }
Pass { Cull Off ZWrite Off
CGPROGRAM
#pragma target 3.5
#pragma vertex vert
#pragma fragment frag
#include "Lights.cginc"
sampler2D _MirrorTex;
float4 frag(vary v):SV_Target {
    float4 a=tex2D(_MainTex,v.uv);
    float2 ripple=float2(ddx(a.a),ddy(a.a));
    float3 n=normalize(float3(ripple.x*.39,1,ripple.y*.48));
    float3 eye=normalize(_WorldSpaceCameraPos-v.world);
    float3 c=lit(v.world,n,eye,a.rgb,55);
    float2 uv=v.proj.xy/v.proj.w+ripple*float2(.009,.028);
    float3 reflected=tex2D(_MirrorTex,uv).rgb;
    float fresnel=pow(1-saturate(dot(eye,n)),4);
    return float4(lerp(c,reflected,saturate(.62-a.a*.64+.23*fresnel)),1);
}
ENDCG
}}}
