using UnityEngine;
using UnityEngine.Rendering;

public sealed partial class Street {
    bool alley;
    float elapsed;
    Material lens;

    void AddSurface(string name,string texture,float emission=0,float metallic=0,float smoothness=.26f) {
        var part=new GameObject(name);
        var mesh=ReadMesh(name);
        bool mist=name=="mist";
        var mat=new Material(Resources.Load<Shader>(mist?"AlleyMist":"AlleySurface"));
        if(texture!=null)mat.mainTexture=Texture(texture);
        if(!mist){
            mat.SetFloat("_Glow",emission);
            mat.SetFloat("_Metallic",metallic);
            mat.SetFloat("_Smoothness",smoothness);
            if(name=="lane"){
                mesh.RecalculateTangents();
                mat.SetFloat("_Bump",.35f);
            }
        }
        part.AddComponent<MeshFilter>().sharedMesh=mesh;
        var renderer=part.AddComponent<MeshRenderer>();
        renderer.sharedMaterial=mat;
        renderer.shadowCastingMode=mist?ShadowCastingMode.Off:ShadowCastingMode.TwoSided;
    }

    static void Lamp(float x,float y,float z,float power,bool shadow=false,bool cold=false) {
        var light=new GameObject("Lamp").AddComponent<Light>();
        light.type=LightType.Point;
        light.transform.position=new Vector3(x,y,z);
        light.range=cold?2.44f:3.6f;
        light.intensity=power*(cold?.26f:.54f);
        light.color=cold?new Color(.72f,.91f,1):new Color(1,.71f,.39f);
        light.shadows=shadow?LightShadows.Soft:LightShadows.None;
        light.shadowBias=.025f;
        light.shadowNormalBias=.28f;
    }

    void SetupAlley(){
        cam.nearClipPlane=.055f;
        cam.farClipPlane=90;
        cam.fieldOfView=.965f*Mathf.Rad2Deg;
        cam.transform.rotation=Quaternion.Euler(-.101f*Mathf.Rad2Deg,-.037f*Mathf.Rad2Deg,0);
        cam.backgroundColor=new Color(.68f,.82f,.98f);
        cam.depthTextureMode=DepthTextureMode.Depth;
        cam.renderingPath=RenderingPath.Forward;
        lens=new Material(Resources.Load<Shader>("AlleyLens"));
        QualitySettings.pixelLightCount=6;
        QualitySettings.shadows=ShadowQuality.All;
        QualitySettings.shadowResolution=ShadowResolution.VeryHigh;
        QualitySettings.shadowDistance=32;
        QualitySettings.shadowCascades=4;
        RenderSettings.ambientMode=AmbientMode.Flat;
        RenderSettings.ambientLight=new Color(.36f,.40f,.49f);
        var sun=new GameObject("Sun").AddComponent<Light>();
        sun.type=LightType.Directional;
        sun.transform.rotation=Quaternion.LookRotation(new Vector3(-.112f,-1,-.47f));
        sun.intensity=1.42f;
        sun.color=new Color(1,.935f,.82f);
        sun.shadows=LightShadows.Soft;
        sun.shadowBias=.025f;
        sun.shadowNormalBias=.36f;
        Lamp(1.48f,2.16f,6.6f,2.85f,true);
        Lamp(1.64f,2.02f,9.1f,2.33f,true);
        Lamp(-1.88f,2.73f,11.62f,1.55f);
        Lamp(-.23f,2.27f,18.98f,3);
        Lamp(-1.24f,1.54f,4.23f,1.42f,false,true);
        AddSurface("lane","lane");
        AddSurface("metal","alloy",0,.22f,.49f);
        AddSurface("shops","shops",.46f);
        AddSurface("shopglass","lane",.50f,0,.23f);
        AddSurface("bulbs",null,1.06f);
        AddSurface("mist","mist");
    }

    void Walk(){
        float t=shot?1.5f:film?frame/30f:elapsed;
        cam.transform.position=new Vector3(.38f-.07f*t,1.27f,-.43f+.77f*t);
        elapsed+=Time.deltaTime;
        frame++;
        if(!film&&!shot&&elapsed>=4)Application.Quit();
    }
}
