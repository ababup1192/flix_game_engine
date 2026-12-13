using System;
using System.IO;
using UnityEngine;
using UnityEngine.Rendering;

public sealed partial class Street : MonoBehaviour {
    bool shot, film;
    string root;
    int frame;
    Camera cam;
    Material bloom;
    Texture2D Texture(string name) {
        var tex=new Texture2D(2,2,TextureFormat.RGBA32,true,false);
        if(!tex.LoadImage(File.ReadAllBytes(Path.Combine(root,"assets",name+".png")))) throw new IOException(name);
        tex.anisoLevel=8;
        tex.wrapMode=name=="atlas"?TextureWrapMode.Clamp:TextureWrapMode.Repeat;
        return tex;
    }
    Mesh ReadMesh(string name) {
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
        return mesh;
    }
    readonly Transform[] signals=new Transform[4];
    Transform Attach(string name,int kind) {
        var mesh=ReadMesh(name);
        var mat=new Material(Resources.Load<Shader>(kind==2?"Road":"City"));
        if(kind==0||kind==6||kind==2||kind==3)
            mat.mainTexture=Texture(kind==0?"stone":kind==2?"wet":name=="signs"?"atlas":name);
        mat.SetFloat("_Kind",kind);
        var parent=new GameObject(name).transform;
        for(int side=1;side>=-1;side-=2) {
            var part=new GameObject("part");
            part.transform.SetParent(parent);
            part.transform.localScale=new Vector3(1,side,1);
            part.AddComponent<MeshFilter>().sharedMesh=mesh;
            part.AddComponent<MeshRenderer>().sharedMaterial=mat;
            if(kind==2)break;
        }
        return parent;
    }
    void Start(){
        root=Environment.GetEnvironmentVariable("STREET_ROOT");
        string mode=Environment.GetEnvironmentVariable("STREET");
        alley=mode=="alley"||mode=="walk"||mode=="stroll";
        film=mode=="film"||mode=="walk";
        shot=!film&&mode!="run"&&mode!="stroll";
        QualitySettings.vSyncCount=1; Application.targetFrameRate=120;
        QualitySettings.antiAliasing=0;
        cam=gameObject.AddComponent<Camera>();
        cam.clearFlags=CameraClearFlags.SolidColor;
        cam.backgroundColor=new Color(.038f,.094f,.155f);
        cam.allowHDR=true;
        if(film||shot) {
            cam.targetTexture=new RenderTexture(1920,1080,24,RenderTextureFormat.ARGB32);
            cam.targetTexture.Create();
            cam.enabled=false;
        }
        bloom=new Material(Resources.Load<Shader>("Bloom"));
        bloom.SetFloat("_Strength",alley?.21f:.69f);
        if(alley){SetupAlley();return;}
        cam.nearClipPlane=.16f;cam.farClipPlane=320;
        cam.fieldOfView=1.09f*Mathf.Rad2Deg;
        cam.transform.SetPositionAndRotation(new Vector3(-4,16.8f,-35),Quaternion.Euler(.317f*Mathf.Rad2Deg,.105f*Mathf.Rad2Deg,0));
        Attach("blocks",0);Attach("alloy",6);Attach("glow",1);Attach("ground",2);Attach("signs",3);Attach("fascia",3);Attach("facade",3);
        var bytes=File.ReadAllBytes(Path.Combine(root,"assets","walk.track"));
        people=BitConverter.ToInt32(File.ReadAllBytes(Path.Combine(root,"assets","walk.route")),0);
        tracks=new float[people*4*1800];
        Buffer.BlockCopy(bytes,0,tracks,0,tracks.Length*4);
        for(int i=0;i<4;i++)signals[i]=Attach("signal"+i,1);
        paint=Resources.Load<Material>("Traffic");
        commands=new CommandBuffer();
        cam.AddCommandBuffer(CameraEvent.AfterForwardOpaque,commands);
        paint.SetFloat("_Kind",8);
        for(int i=0;i<8;i++)Group("p"+i,0);
        for(int i=1;i<=4;i++)Group("limb"+i,i);
        for(int i=0;i<5;i++)Group("car"+i,5);
        Debug.Log("render "+cam.pixelWidth+" x "+cam.pixelHeight);
    }
    void OnDestroy(){
        if(commands!=null){
            if(cam!=null)cam.RemoveCommandBuffer(CameraEvent.AfterForwardOpaque,commands);
            commands.Release();
        }
    }
    class Batch {
        public Mesh mesh;
        public int part;
        public Matrix4x4[] transforms;
        public float[] paths;
    }
    float[] tracks;
    int people;
    Material paint;
    CommandBuffer commands;
    readonly System.Collections.Generic.List<Batch> batches=new System.Collections.Generic.List<Batch>();
    void Group(string id,int part){
        string file=part>0&&part<5?"walk":id;
        var bytes=File.ReadAllBytes(Path.Combine(root,"assets",file+".route"));
        int n=BitConverter.ToInt32(bytes,0);
        var b=new Batch{mesh=ReadMesh(id),part=part,transforms=new Matrix4x4[n],paths=new float[n*9]};
        Buffer.BlockCopy(bytes,4,b.paths,0,n*36);
        batches.Add(b);
    }
    static float Distance(float u){return u<0?0:u<2?2.5f*u*u:10*(u-1);}
    static readonly float[] swing={0,.49f,-.49f,-.36f,.36f,0};
    void Draw(Batch b,float t){
        var a=b.paths;
        int p=b.part, offset=4*people*Mathf.RoundToInt(t*30);
        float pivot=p==0||p==5?0:p<=2?.83f:1.385f;
        for(int j=0;j<b.transforms.Length;j++){
            int i=9*j;
            int k=offset+4*(int)a[i+6];
            float scale=a[i+5], d=p==5?Distance(t-a[i+7]):0;
            float x=p==5?a[i]+d*a[i+2]:tracks[k];
            float z=p==5?a[i+1]+d*a[i+3]:tracks[k+1];
            float yaw=p==5?a[i+4]:tracks[k+2];
            float step=p==5?0:tracks[k+3];
            var pos=new Vector3(x,(pivot+.042f*step*step)*scale,z);
            var rot=Quaternion.Euler(swing[p]*step*Mathf.Rad2Deg,yaw*Mathf.Rad2Deg,0);
            b.transforms[j]=Matrix4x4.TRS(pos,rot,Vector3.one*scale);
        }
        commands.DrawMeshInstanced(b.mesh,0,paint,0,b.transforms,b.transforms.Length);
    }
    void Update(){
        if(alley){Walk();return;}
        float t=shot?14:film?(frame<120?12+frame/30f:34+(frame-120)/30f):frame/30f;
        int phase=t<31?0:t>=32&&t<45?1:t>=46&&t<59?2:3;
        for(int i=0;i<4;i++)signals[i].gameObject.SetActive(i==phase);
        float d=-16+Distance(t-(t>=46?46:32));
        Shader.SetGlobalVector("_Beam",new Vector4(t>=46?-1.7f:d,.82f,t>=46?d:1.7f,0));
        commands.Clear();
        foreach(var b in batches)Draw(b,t);
        if(!shot&&!film)Debug.Log("frame "+frame+" "+(long)(Time.realtimeSinceStartupAsDouble*1e9));
        if(++frame>=1800&&!film)Application.Quit();
    }
    void OnRenderImage(RenderTexture src, RenderTexture dst){
        RenderTexture focused=null;
        if(alley){
            focused=RenderTexture.GetTemporary(src.width,src.height,0,RenderTextureFormat.ARGBHalf);
            Graphics.Blit(src,focused,lens);
            src=focused;
        }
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
        if(focused!=null)RenderTexture.ReleaseTemporary(focused);
        RenderTexture.ReleaseTemporary(tmp);RenderTexture.ReleaseTemporary(glow);
    }
    void Save(int w,int h,string path){
        var img=new Texture2D(w,h,TextureFormat.RGB24,false);
        img.ReadPixels(new Rect(0,0,w,h),0,0);
        img.Apply();
        File.WriteAllBytes(Path.Combine(root,"debug",path),img.EncodeToPNG());
        Destroy(img);
    }
    void LateUpdate(){
        if(film||shot){
            var prev=RenderTexture.active;
            cam.Render();
            RenderTexture.active=cam.targetTexture;
            var prefix=alley?"unity-alley":"unity";
            Save(1920,1080,prefix+(shot?".png":"/frame-"+frame+".png"));
            RenderTexture.active=prev;
            if(shot||frame>=(alley?120:240))Application.Quit();
        }
    }
}
