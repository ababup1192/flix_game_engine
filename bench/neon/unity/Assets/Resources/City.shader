Shader "Kirisame/City" {
Properties { _MainTex ("Atlas",2D)="white"{} }
SubShader {Pass { Cull Off
CGPROGRAM
#pragma target 3.5
#pragma vertex vert
#pragma fragment frag
#include "Lights.cginc"
float4 frag(vary v):SV_Target {
    float3 c=v.rgb*tex2D(_MainTex,v.uv).rgb;
    if(_Kind==0||_Kind>=6){
        float3 n=normalize(v.norm+float3(ddx(c.r),ddy(c.g),0)*.34);
        float3 e=normalize(_WorldSpaceCameraPos-v.world);
        float power=_Kind==6?72:(_Kind==7?16:33);
        c=lit(v.world,n,e,c,power);
        if(_Kind==6)c+=pow(1-saturate(abs(dot(n,e))),4)*float3(.015,.031,.043);
    }
    else if(_Kind==5)c=c*1.15+pow(1-abs(dot(normalize(v.norm),normalize(_WorldSpaceCameraPos-v.world))),4)*float3(.04,.13,.18);
    else c*=(_Kind==4?.55:1.6);
    float depth=distance(v.world,_WorldSpaceCameraPos);
    return float4(lerp(c,float3(.012,.063,.133),1-exp(-depth*.011)),1);
}
ENDCG
}}}
