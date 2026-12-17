Shader "Ala/Curtain" {
 Properties { _MainTex ("Cloth", 2D) = "white" {} _Gathered ("Gathered", Range(0,1)) = 0 }
 SubShader { Cull Off ZWrite Off ZTest Always
 Pass { CGPROGRAM
 #pragma vertex vert_img
 #pragma fragment frag
 #include "UnityCG.cginc"
 sampler2D _MainTex;
 float _Gathered;
 fixed4 frag(v2f_img i):SV_Target {
 float width=1.0-0.67*_Gathered;
 float anchor=0.048;
 float u=(i.uv.x-anchor)/width;
 float folds=sin(90.0*u+0.7*sin((1-i.uv.y)*3.0));
 float sourceX=anchor+u+0.005*_Gathered*folds*smoothstep(0.0,0.12,u);
 fixed4 cloth=tex2D(_MainTex,float2(saturate(sourceX),i.uv.y));
 cloth.rgb*=1.0-_Gathered*(0.10+0.10*folds);
 cloth.a*=step(0.0,sourceX)*step(sourceX,1.0);
 return cloth;
 }
 ENDCG } }
}
