Shader "Crossing/AlleySurface" {
Properties {
    _MainTex ("Albedo",2D)="white"{}
    _Bump ("Height",Float)=0
    _Glow ("Emission",Float)=0
    _Metallic ("Metallic",Float)=0
    _Smoothness ("Smoothness",Float)=0
}
SubShader {
    Tags { "RenderType"="Opaque" }
    Cull Off
    CGPROGRAM
    #pragma surface surf Standard fullforwardshadows addshadow
    #pragma target 3.5
    sampler2D _MainTex;
    float4 _MainTex_TexelSize;
    half _Bump, _Glow, _Metallic, _Smoothness;
    struct Input {float2 uv_MainTex; float4 color:COLOR;};
    void surf(Input i,inout SurfaceOutputStandard o){
        float2 uv=i.uv_MainTex;
        half3 tex=tex2D(_MainTex,uv).rgb;
        half3 c=tex*i.color.rgb;
        o.Albedo=c;
        o.Metallic=_Metallic;
        o.Smoothness=_Smoothness;
        o.Emission=c*_Glow;
        if(_Bump>0){
            float2 t=_MainTex_TexelSize.xy;
            half dx=tex2D(_MainTex,uv+float2(t.x,0)).g-tex.g;
            half dy=tex2D(_MainTex,uv+float2(0,t.y)).g-tex.g;
            o.Normal=normalize(half3(-dx*_Bump,-dy*_Bump,1));
        }
    }
    ENDCG
}
}
