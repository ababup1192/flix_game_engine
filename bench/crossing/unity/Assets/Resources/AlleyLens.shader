Shader "Crossing/AlleyLens" {
Properties { _MainTex ("Scene",2D)="white"{} }
SubShader {
    Cull Off ZWrite Off ZTest Always
    Pass {
        CGPROGRAM
        #pragma target 3.5
        #pragma vertex vert_img
        #pragma fragment frag
        #include "UnityCG.cginc"
        sampler2D _MainTex;
        float4 _MainTex_TexelSize;
        UNITY_DECLARE_DEPTH_TEXTURE(_CameraDepthTexture);
        float depth(float2 uv){
            return LinearEyeDepth(SAMPLE_DEPTH_TEXTURE(_CameraDepthTexture,uv));
        }
        half4 frag(v2f_img i):SV_Target{
            float2 uv=i.uv;
            float z=depth(uv);
            float2 slope=(uv*2-1)/float2(UNITY_MATRIX_P._m00,UNITY_MATRIX_P._m11);
            float dist=z*length(float3(slope,1));
            float radius=.0046*smoothstep(3.48,9.72,abs(dist-6.3));
            float2 axis=float2(_ScreenParams.y/_ScreenParams.x,1);
            half3 color=tex2D(_MainTex,uv).rgb;
            float weight=1,occ=0;
            // Depth differences reject distant pixels at foreground edges.
            for(int j=0;j<16;j++){
                float2 dir;
                sincos(j*2.399963,dir.x,dir.y);
                float2 delta=dir*axis*sqrt((j+.5)/16);
                float2 tap=uv+radius*delta;
                float w=smoothstep(-.4,-.03,depth(tap)-z);
                color+=tex2D(_MainTex,tap).rgb*w;
                weight+=w;
                float dz=z-depth(uv+delta*(.15/max(.75,z)));
                occ+=smoothstep(.035,.11,dz)*(1-smoothstep(.11,.32,dz));
            }
            color*=saturate(1-occ*.045)/weight;
            float fog=1-exp(-.012*max(0,dist-1.4));
            // Compress the brightest sunlight before extracting bloom.
            color=color/(1+.38*color);
            return half4(lerp(color,half3(.38,.34,.285),fog),1);
        }
        ENDCG
    }
}
}
