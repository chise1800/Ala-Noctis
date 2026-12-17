Shader "Ala/Nightmare" {
 Properties { _Density ("Density",Float)=0.055 _Shade ("Shade",Float)=0.24 _Flicker ("Flicker",Float)=1 }
 SubShader { Cull Off ZWrite Off ZTest Always
 Pass { CGPROGRAM
 #pragma vertex vert_img
 #pragma fragment frag
 #include "UnityCG.cginc"
 float _Density,_Shade,_Flicker;
 fixed4 frag(v2f_img i):SV_Target {
 float2 pixel=floor(i.uv*float2(1920,1080)*0.82);
 float3 p=frac((pixel.xyx+_Flicker*floor(_Time.y*12.0))*0.1031);
 p+=dot(p,p.yzx+33.33);
 float n=frac((p.x+p.y)*p.z);
 float2 delta=i.uv-0.5;
 float alpha=_Shade+0.34*dot(delta,delta);
 float grain=max(0,n-0.45)*_Density/max(0.001,alpha);
 return fixed4(grain,grain,grain,alpha);
 }
 ENDCG } }
}
