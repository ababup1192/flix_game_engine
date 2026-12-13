Shader "Crossing/AlleyMist" {
Properties { _MainTex ("Mist",2D)="white"{} }
SubShader {
    Tags { "Queue"="Transparent" "RenderType"="Transparent" }
    Pass {
        Cull Off ZWrite Off Blend SrcAlpha OneMinusSrcAlpha
        CGPROGRAM
        #pragma vertex vert_img
        #pragma fragment frag
        #include "UnityCG.cginc"
        sampler2D _MainTex;
        half4 frag(v2f_img i):SV_Target{
            half4 c=tex2D(_MainTex,i.uv);
            return half4(c.rgb*1.34,c.a*.30);
        }
        ENDCG
    }
}
}
