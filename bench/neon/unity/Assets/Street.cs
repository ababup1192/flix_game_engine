using System;
using System.IO;
using UnityEngine;
using UnityEngine.Rendering;

public sealed class Street : MonoBehaviour {
    bool shot, film;
    string root;
    int frame;
    Transform rain, train, cab, shuttle, ball, lantern;
    float angle=-.24f,omega=.08f,y=.72f,speed=3.8f;
    void Place(Transform part,Vector3 pos, Vector3 rot){
        // Reflect the complete world transform, including its translation.
        var m=part.GetChild(0);
        m.SetPositionAndRotation(pos,Quaternion.Euler(rot*Mathf.Rad2Deg));
        var mirror=part.GetChild(1);
        mirror.SetPositionAndRotation(new Vector3(pos.x,-pos.y,pos.z),Quaternion.Euler(new Vector3(-rot.x,rot.y,-rot.z)*Mathf.Rad2Deg));
    }
    void Motion(float t){
        if(!shot&&frame>0){
            omega+=(2.6f*Mathf.Sin((frame-1)*.061f)-8.2f*Mathf.Sin(angle)-.58f*omega)/60;
            angle+=omega/60;
            speed-=9.81f/60;y+=speed/60;
            if(y<=.23f){y=.23f;speed=speed<-.23f?-.76f*speed:0;}
        }
        Place(cab,new Vector3(-4.7f+2.95f*t,5.45f+.21f*Mathf.Sin(3*t),2.1f+.45f*t),new Vector3(.05f,-.39f,.04f*Mathf.Cos(3*t)));
        Place(shuttle,new Vector3(1.44f,3.68f+.17f*Mathf.Sin(2*t),8.5f+7.6f*t),new Vector3(.04f,-1.57f,0));
        Place(lantern,new Vector3(3.8f,3.65f,.38f),new Vector3(0,0,angle));
        Place(ball,new Vector3(-2.4f+.89f*t,y,-1.28f+.53f*t),new Vector3(0,0,-3.86f*t));
    }
    Camera cam;
    Material bloom;
    Texture2D Texture(string name) {
        var tex=new Texture2D(2,2,TextureFormat.RGBA32,true,false);
        if(!tex.LoadImage(File.ReadAllBytes(Path.Combine(root,"assets",name+".png")))) throw new IOException(name);
        tex.anisoLevel=8;
        tex.wrapMode=name=="atlas"?TextureWrapMode.Clamp:TextureWrapMode.Repeat;
        return tex;
    }
    Transform Attach(string name,int kind) {
        var mesh=new Mesh {indexFormat=IndexFormat.UInt32};
        using(var reader=new BinaryReader(File.OpenRead(Path.Combine(root,"assets",name+".bin")))){
            int n=reader.ReadInt32(), k=reader.ReadInt32();
            var p=new Vector3[n];var norm=new Vector3[n];var uv=new Vector2[n];var col=new Color[n];
            var ids=new int[k];
            for(int i=0;i<n;i++){
                p[i]=new Vector3(reader.ReadSingle(),reader.ReadSingle(),reader.ReadSingle());
                norm[i]=new Vector3(reader.ReadSingle(),reader.ReadSingle(),reader.ReadSingle());
                col[i]=new Color(reader.ReadSingle(),reader.ReadSingle(),reader.ReadSingle());
                uv[i]=new Vector2(reader.ReadSingle(),1-reader.ReadSingle());
            }
            for(int i=0;i<k;i++) ids[i]=reader.ReadInt32();
            mesh.vertices=p;mesh.normals=norm;mesh.uv=uv;mesh.colors=col;mesh.triangles=ids;
        }
        var mat=new Material(Resources.Load<Shader>(kind==2?"Road":"City"));
        if(kind==0||kind==6||kind==7)mat.mainTexture=Texture(kind==0?"stone":name);
        if(kind==2||kind==3)mat.mainTexture=Texture(kind==2?"wet":"atlas");
        mat.SetFloat("_Kind",kind);
        var parent=new GameObject(name).transform;
        for(int side=1;side>=-1;side-=2) {
            var part=new GameObject("part");
            part.transform.SetParent(parent);
            part.transform.localScale=new Vector3(1,side,1);
            part.AddComponent<MeshFilter>().sharedMesh=mesh;
            part.AddComponent<MeshRenderer>().sharedMaterial=mat;
            if(kind==2||name=="rain")break;
        }
        return parent;
    }
    void Start(){
        root=Environment.GetEnvironmentVariable("STREET_ROOT");film=Environment.GetEnvironmentVariable("STREET")=="film";
        shot=!film&&Environment.GetEnvironmentVariable("STREET")!="run";
        QualitySettings.vSyncCount=1; Application.targetFrameRate=120;
        QualitySettings.antiAliasing=0;
        cam=gameObject.AddComponent<Camera>();
        cam.clearFlags=CameraClearFlags.SolidColor;
        cam.backgroundColor=new Color(.06f,.16f,.23f);
        cam.allowHDR=true;
        if(film) {
            cam.targetTexture=new RenderTexture(1920,1080,24,RenderTextureFormat.ARGB32);
            cam.targetTexture.Create();
            cam.enabled=false;
        }
        cam.nearClipPlane=.07f;cam.farClipPlane=260;
        cam.fieldOfView=1.225f*Mathf.Rad2Deg;
        cam.transform.rotation=Quaternion.Euler(-.143f*Mathf.Rad2Deg,0,0);
        bloom=new Material(Resources.Load<Shader>("Bloom"));
        Attach("blocks",0);Attach("alloy",6);Attach("timber",7);Attach("glow",1);Attach("ground",2);Attach("signs",3);
        cab=Attach("cab",5);shuttle=Attach("shuttle",5);lantern=Attach("lantern",1);ball=Attach("ball",8);
        rain=Attach("rain",4);train=Attach("train",1);
    }
    void Update(){
        float t=shot?0:frame/60f;
        cam.transform.position=new Vector3(0,1.76f,-3.9f-2*Mathf.Cos(.8f*t));
        Motion(t);
        train.position=new Vector3(12*Mathf.Sin(.65f*t),0,0);
        rain.position=new Vector3(-.35f,-8,0)*(t%1);
        if(!shot&&!film)Debug.Log("frame "+frame+" "+(long)(Time.realtimeSinceStartupAsDouble*1e9));
        if(++frame>=240&&!film)Application.Quit();
    }
    void OnRenderImage(RenderTexture src, RenderTexture dst){
        var glow=RenderTexture.GetTemporary(src.width/4,src.height/4,0,RenderTextureFormat.ARGBHalf);
        var tmp=RenderTexture.GetTemporary(glow.width,glow.height,0,RenderTextureFormat.ARGBHalf);
        Graphics.Blit(src,glow,bloom,0);
        for(int i=0;i<3;i++){
            bloom.SetVector("_Axis",new Vector4((1<<i)/(float)glow.width,0,0,0));
            Graphics.Blit(glow,tmp,bloom,1);
            bloom.SetVector("_Axis",new Vector4(0,(1<<i)/(float)glow.height,0,0));
            Graphics.Blit(tmp,glow,bloom,1);
        }
        bloom.SetTexture("_Light",glow);
        Graphics.Blit(src,dst,bloom,2);
        RenderTexture.ReleaseTemporary(tmp);RenderTexture.ReleaseTemporary(glow);
    }
    void Save(int w,int h,string path){
        var img=new Texture2D(w,h,TextureFormat.RGB24,false);
        img.ReadPixels(new Rect(0,0,w,h),0,0);
        img.Apply();
        File.WriteAllBytes(Path.Combine(root,"debug",path),img.EncodeToPNG());
        Destroy(img);
    }
    System.Collections.IEnumerator Capture(){
        yield return new WaitForEndOfFrame();
        Save(Screen.width,Screen.height,"unity.png");
        Application.Quit();
    }
    void LateUpdate(){
        if(film){
            var prev=RenderTexture.active;
            cam.Render();
            RenderTexture.active=cam.targetTexture;
            Save(1920,1080,"unity/frame-"+frame+".png");
            RenderTexture.active=prev;
            if(frame>=240)Application.Quit();
        } else if(shot&&frame==24)StartCoroutine(Capture());
    }
}
