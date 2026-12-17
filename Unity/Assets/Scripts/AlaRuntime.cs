using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Newtonsoft.Json.Linq;
using UnityEngine;
using UnityEngine.Video;

public sealed class AlaRuntime : MonoBehaviour
{
    const string Menu="490:147", DayOne="574:86", DayTwo="584:266", Bedroom="560:449", Key="574:231", Beer="574:234", UseKey="596:226", FridgeTwo="586:412";
    const string PhoneOne="560:701", PhoneTwo="586:398";
    const string ClosedPhone="art/mobile_close_680e921.webp", OpenPhoneTexture="art/phone_open_hud.png";
    static readonly HashSet<string> CrossRooms=new() {Bedroom,"586:368","572:269","586:345","601:309"};
    static readonly HashSet<string> Drawer=new() {"472:12","472:13","472:14","483:8","486:69","478:15","486:27","486:57","478:5","478:6"};
    static readonly HashSet<string> Smoke=new() {"574:159","574:182","574:194","574:202"};
    static readonly HashSet<string> Fridge=new() {"569:237","569:231","569:229",Key,Beer,FridgeTwo};
    static readonly Dictionary<string,string> Cues=new(){
        {DayOne,"chapter"},{DayTwo,"night_hit"},{"596:178","handle"},{Key,"pickup"},{Beer,"pickup"},
        {"572:247","draw_left"},{"572:386","draw_right"},{"574:159","lighter"},{"574:182","voices"},
        {"574:194","voices_rise"},{"574:202","blackout"},{UseKey,"bolt"},{"601:292","hinge"}};
    JObject flow,scenes,animations;
    readonly Dictionary<string,Texture2D> textures=new();
    readonly Dictionary<string,AudioClip> clips=new();
    readonly Dictionary<string,Font> fonts=new();
    JArray nodes,hits,phoneNodes,phoneHits;
    JObject highlighted,pending;
    readonly Stack<(string id,Rect rect)> previews=new();
    string current="",shown="",phone="",modal="",room="",backdrop="",bedName="";
    int day=1,stepIndex;
    bool key,beer,door,medicine,declined,desk,reduced=true,full=true,keyboardApproach;
    float worldX,targetX,cameraX,authoredOrigin,facing,animClock,stepClock,timer=-1,fade,curtain,curtainTarget;
    float introClock;
    Rect renderViewport;
    Vector2 phoneOrigin,gaze,lastMouse=new(-999,-999);
    Rect contact;
    Dictionary<string,float> positions=new();
    AudioSource bed,tail,effect,foot,pulse;
    float bedMix=1;
    VideoPlayer video;
    Material curtainMaterial, nightmareMaterial;
    RenderTexture curtainTexture,nightmareTexture;
    float lastCurtain=-1;
    int lastNightFrame=-1;
    int lastNightMode=-1;
    bool lastNightReduced;
    Texture2D lastCurtainSource;
    bool effectFailureLogged;
    bool EffectsDisabled => Environment.GetCommandLineArgs().Contains("--safe-render");
    RenderTexture introTexture;
    bool intro;
    string destination="";
    float crossing=-1;
    string error="";
    string Slot => Path.Combine(Application.persistentDataPath,"progress.json");
    static readonly Matrix4x4 Identity=Matrix4x4.identity;
    static string S(JToken o,string name,string fallback="") => (string)o?[name]??fallback;
    static bool B(JToken o,string name,bool fallback=false) => (bool?)o?[name]??fallback;
    static float F(JToken o,string name,float fallback=0) => (float?)o?[name]??fallback;
    static float N(JToken a,int i,float fallback=0) => a!=null && a.Count()>i?(float)a[i]:fallback;
    static JArray Arr(JToken o,string name) => o?[name] as JArray??new JArray();
    static JObject Clone(JToken o) => (JObject)o.DeepClone();
    static JArray CloneArray(JToken o) => o==null?new JArray():(JArray)o.DeepClone();
    static Rect RectOf(JToken a) => new(N(a,0),N(a,1),N(a,2),N(a,3));
    static Color Col(JToken a,Color fallback) => a==null?fallback:new Color(N(a,0),N(a,1),N(a,2),N(a,3,1));
    static string Parent(string name) { int i=name.LastIndexOf('/'); return i<0?"":name.Substring(0,i); }
    static string Leaf(string name) { int i=name.LastIndexOf('/'); return i<0?name:name.Substring(i+1); }
    static bool Has(string value,params string[] candidates) => candidates.Contains(value);
    JObject Data(string id) => flow?[id] as JObject;
    JObject Node(JArray array,string name) => array?.OfType<JObject>().FirstOrDefault(n=>S(n,"name")==name);
    JObject Action(JToken h,string ev="ON_CLICK",string type="") => Arr(h,"a").OfType<JObject>().FirstOrDefault(a=>S(a,"event")==ev&&(type==""||S(a,"type")==type));
    static JObject Area(Rect r,string to,string label,bool approach=false,string space="")=>new(){
        ["r"]=new JArray(r.x,r.y,r.width,r.height),["label"]=label,["approach"]=approach,["space"]=space,
        ["a"]=new JArray(new JObject{["event"]="ON_CLICK",["type"]="NAVIGATE",["to"]=to,["time"]=0.2})};
    T Resource<T>(string p) where T:UnityEngine.Object => Resources.Load<T>("Ala/"+p);
    Texture2D Tex(string p)
    {
        if(string.IsNullOrEmpty(p)) return null;
        if(!textures.TryGetValue(p,out var t)) textures[p]=t=Resource<Texture2D>(p);
        return t;
    }
    Font FontAt(string p)
    {
        if(!fonts.TryGetValue(p,out var f)) fonts[p]=f=Resource<Font>(p);
        return f;
    }
    AudioClip Clip(string name)
    {
        if(!clips.TryGetValue(name,out var c)) clips[name]=c=Resource<AudioClip>("audio/"+name);
        return c;
    }
    AudioSource Channel(bool loop=false)
    {
        var a=gameObject.AddComponent<AudioSource>(); a.playOnAwake=false;a.loop=loop;a.spatialBlend=0;return a;
    }
    void Awake()
    {
        try {
            if(!Camera.main){var g=new GameObject("Main Camera");g.tag="MainCamera";var cam=g.AddComponent<Camera>();cam.clearFlags=CameraClearFlags.SolidColor;cam.backgroundColor=Color.black;g.AddComponent<AudioListener>();}
            var a=Resource<TextAsset>("flow");var b=Resource<TextAsset>("scenes");var c=Resource<TextAsset>("animations");
            if(!a||!b||!c) throw new Exception("Missing converted assets. Run Unity/Tools/import_godot.py.");
            flow=JObject.Parse(a.text);scenes=JObject.Parse(b.text);animations=JObject.Parse(c.text);
            var curtainShader=Resources.Load<Shader>("AlaCurtain");if(curtainShader)curtainMaterial=new Material(curtainShader);
            var nightmareShader=Resources.Load<Shader>("AlaNightmare");if(nightmareShader)nightmareMaterial=new Material(nightmareShader);
            bed=Channel(true);tail=Channel(true);effect=Channel();foot=Channel();pulse=Channel(true);pulse.clip=Clip("monitor");pulse.volume=.18f;
            full=PlayerPrefs.GetInt("AlaFullscreen",1)==1;reduced=PlayerPrefs.GetInt("AlaReduced",1)==1;
            Screen.SetResolution(full?Display.main.systemWidth:1280,full?Display.main.systemHeight:720,full?FullScreenMode.FullScreenWindow:FullScreenMode.Windowed);
            var cursor=Tex("art/inspect_cursor.png");if(cursor) Cursor.SetCursor(cursor,new Vector2(2,3),CursorMode.Auto);
            QualitySettings.vSyncCount=1;
            Application.targetFrameRate=60;
            if(Environment.GetCommandLineArgs().Contains("--skip-intro")) Go(Menu);
            else if(Environment.GetCommandLineArgs().Contains("--flow=1")) Go("421:10");
            else PlayIntro();
        } catch(Exception e){error=e.ToString();Debug.LogException(e);}
    }
    void PlayIntro()
    {
        if(intro)return;
        intro=true;introClock=0;Cursor.visible=false;
        if(bed)bed.Pause();
        if(!video){
            video=gameObject.AddComponent<VideoPlayer>();video.playOnAwake=false;
            video.source=VideoSource.Url;video.renderMode=VideoRenderMode.RenderTexture;
            introTexture=new RenderTexture(1920,1080,0);introTexture.Create();video.targetTexture=introTexture;
            video.audioOutputMode=VideoAudioOutputMode.Direct;video.controlledAudioTrackCount=1;
            video.loopPointReached+=_=>EndIntro();video.errorReceived+=(_,msg)=>{Debug.LogWarning(msg);EndIntro();};
        }
        video.url=new Uri(Path.Combine(Application.streamingAssetsPath,"intro.mp4")).AbsoluteUri;
        video.Play();
    }
    void EndIntro()
    {
        if(!intro)return;intro=false;Cursor.visible=true;video.Stop();
        if(current==Menu)bed.UnPause();else Go(Menu);
    }
    JArray LoadScene(string id)
    {
        var path=S(Data(id),"scene").Replace("res://","");
        if(scenes[path] is not JArray a)throw new Exception("Missing scene "+id);
        return CloneArray(a);
    }
    void Go(string id,float seconds=0)
    {
        if(Data(id)==null){Debug.LogError("Unknown screen "+id);return;}
        pending=null;ClosePhone();previews.Clear();
        if(id==DayTwo)day=2;
        if(id==Key)key=true;if(id==Beer)beer=true;
        if(id=="478:15")medicine=true;if(id=="486:69")declined=true;if(id=="428:44")desk=true;
        if(id==UseKey){key=false;door=true;}
        current=id;Show(id,seconds);
        if(id!=Menu)Save();
    }
    void Show(string id,float seconds=0)
    {
        ClearHighlight();
        string previous=shown;shown=id;nodes=LoadScene(id);hits=CloneArray(Data(id)["hits"]);
        EnterRoom();
        foreach(var h in hits.OfType<JObject>())
            if(Has(S(Action(h),"to"),"569:219",FridgeTwo,"569:221","472:12"))h["approach"]=true;
        if(id=="596:178"&&day==1&&!medicine){
            var n=Node(nodes,"you_tried_to_open_the_door_handle_but__8");if(n!=null)n["overrideText"]="Not now.";
            foreach(var h in hits){var a=Action(h);if(S(a,"to")=="596:193")a["to"]=Bedroom;}
        }
        if(Drawer.Contains(id)){
            foreach(var n in LoadScene(Bedroom).OfType<JObject>().Where(n=>S(n,"tex")==ClosedPhone||S(n,"name").StartsWith("ikonka_")))nodes.Add(n.DeepClone());
            var h=Arr(Data(Bedroom),"hits").FirstOrDefault(h=>S(Action(h),"type")=="OVERLAY");if(h!=null)hits.Add(h.DeepClone());
        }
        if(room=="bedroom"&&door&&Has(id,"586:368","601:292"))Node(nodes,backdrop)["tex"]="art/image_26ca444.webp";
        ClampRoomCamera();
        if(room=="bedroom"&&!door&&Has(id,Bedroom,"586:368","596:178","596:193")){
            var n=new JObject{["name"]="Panorama/DoorFocus",["kind"]="Sprite2D",["tex"]="art/door_focus.png",["visible"]=Has(id,"596:178","596:193"),["centered"]=false,["matrix"]=new JArray(-1,0,0,1,2626,0)};
            nodes.Insert(nodes.IndexOf(Node(nodes,backdrop))+1,n);
            foreach(var h in hits.OfType<JObject>().Where(h=>S(h,"label")=="Rectangle 35"))h["hover"]=new JArray("Panorama/DoorFocus");
        }
        if(room=="kitchen"){
            string src=day==2?"586:345":"572:269";
            if(!hits.Any(h=>Has(S(Action(h),"to"),Bedroom,"586:368")))
                foreach(var h in Arr(Data(src),"hits").OfType<JObject>().Where(h=>B(h,"door"))){
                    var copy=Clone(h);copy["r"][0]=N(copy["r"],0)+277-authoredOrigin;hits.Add(copy);
                }
            hits.Add(Area(new Rect(24,106,478,620),day==1?"569:241":"586:357","Window",true,"room_world"));
        }
        var overlay=hits.FirstOrDefault(h=>S(Action(h),"type")=="OVERLAY");
        if(overlay!=null){overlay.Remove();hits.Add(overlay);}
        if(id=="421:10")
            foreach(var h in Arr(Data("472:49"),"hits").Where(h=>S(Action(h),"to")!="472:12"))hits.Add(h.DeepClone());
        if(id==FridgeTwo){
            var n=Node(nodes,"kuhnya_sceny_1_1");
            if(!key&&!door){if(n!=null)n["tex"]="art/kuhnya_scen_devr_6c8c71d.jpg";hits.Add(Area(new Rect(960,722,376,198),Key,"Living room key"));}
            else if(beer){if(n!=null)n["tex"]="art/kuhnya_sceny_pivo_4dfc6f7.jpg";}
            else{if(n!=null)n["tex"]="art/kuhnya_scen_klyuch_6f02d18.jpg";hits.Add(Area(new Rect(577,540,224,364),Beer,"Can of beer"));}
        }
        if(id==Menu&&ReadSave()!=null)AddContinue();
        curtainTarget=Has(id,"572:247")?.58f:Has(id,"572:386","572:410","574:103","574:113","572:425","586:357")?1:0;
        if(!Has(id,"572:247","572:386"))curtain=curtainTarget;
        fade=!reduced&&seconds>0&&crossing<0?Mathf.Min(.6f,seconds):0;
        ChangeSound(previous,id);
        timer=Data(id)["timer"]!=null?F(Data(id)["timer"],"delay",-1):-1;
    }
    void AddContinue()
    {
        foreach(var n in nodes.OfType<JObject>()){
            string name=S(n,"name");
            if(name.Contains("Brush")||n["text"]!=null){
                var a=n["matrix"];a[5]=585+(N(a,5)-402)*.72f;
                for(int i=0;i<4;i++)a[i]=N(a,i)*.85f;
            }
        }
        foreach(var h in hits.OfType<JObject>()){
            var r=h["r"];r[1]=585+(N(r,1)-402)*.72f;r[2]=N(r,2)*.85f;r[3]=N(r,3)*.72f;
        }
        foreach(var pair in new[]{("NewGameBrush","ContinueBrush"),("NewGameBrushRed","ContinueBrushRed"),("new_game_7","ContinueLabel")}){
            var n=Node(nodes,pair.Item1);if(n==null)continue;var copy=Clone(n);copy["name"]=pair.Item2;copy["matrix"][5]=N(copy["matrix"],5)-166;
            if(pair.Item2=="ContinueLabel")copy["overrideText"]="Continue";nodes.Add(copy);
        }
        var h0=Clone(hits[0]);h0["r"][1]=N(h0["r"],1)-166;h0["label"]="Continue";h0["hover"]=new JArray("ContinueBrushRed");h0["a"][0]["to"]="@continue";hits.Add(h0);
    }
    void EnterRoom()
    {
        string next=Node(nodes,"Panorama")!=null?"bedroom":Node(nodes,"rooms_kuhnya_1_1")!=null?"kitchen":Node(nodes,"rooms_gostinaya_2_0")!=null?"living_room":"";
        backdrop=next=="bedroom"?"Panorama":next=="kitchen"?"rooms_kuhnya_1_1":next=="living_room"?"rooms_gostinaya_2_0":"";
        if(next==""){room="";return;}
        var n=Node(nodes,backdrop);
        authoredOrigin=n["region"]!=null?N(n["region"],0):-N(n["matrix"],4);
        n.Remove("region");
        bool entered=room!=next;room=next;
        if(entered){worldX=ClampX(positions.TryGetValue(room,out var x)?x:room=="bedroom"?640:room=="kitchen"?1080:1250);targetX=worldX;facing=0;cameraX=CameraTarget();animClock=0;}
        ClampRoomCamera();
    }
    float RoomWidth()
    {
        var t=Tex(S(Node(nodes,backdrop),"tex"));return t?t.width:1920;
    }
    float ClampX(float x)
    {
        float min=room=="bedroom"?300:room=="kitchen"?175:280;
        float max=room=="bedroom"?2300:room=="kitchen"?1880:2310;
        return Mathf.Clamp(x,min,Mathf.Max(min,Mathf.Min(max,RoomWidth()-120)));
    }
    float CameraTarget()=>Mathf.Clamp(worldX+facing*175-960,0,Mathf.Max(0,RoomWidth()-1920));
    void ClampRoomCamera()
    {
        if(room=="")return;
        worldX=ClampX(worldX);targetX=ClampX(targetX);
        cameraX=Mathf.Clamp(cameraX,0,Mathf.Max(0,RoomWidth()-1920));
    }
    Matrix4x4 Local(JObject n,bool stage)
    {
        var a=n["matrix"];
        Matrix4x4 m=Identity;m.m00=N(a,0,1);m.m10=N(a,1);m.m01=N(a,2);m.m11=N(a,3,1);m.m03=N(a,4);m.m13=N(a,5);
        if(stage){
            string name=S(n,"name");
            if(name==backdrop&&room!="")m.m03=-cameraX;
            else if(room=="kitchen"&&Parent(name)==""&&S(n,"kind").Contains("Sprite")&&!name.StartsWith("mobile_")&&!name.StartsWith("ikonka_"))m.m03+=authoredOrigin-cameraX;
            if(shown==Menu&&name=="Eyes"){m.m03+=gaze.x;m.m13+=gaze.y;}
        }
        return m;
    }
    Matrix4x4 World(JArray list,JObject n,bool stage)
    {
        Matrix4x4 m=Local(n,stage);string parent=Parent(S(n,"name"));
        if(parent!=""&&Node(list,parent) is JObject p)m=World(list,p,stage)*m;
        return m;
    }
    bool Visible(JArray list,JObject n)
    {
        if(!B(n,"visible",true))return false;
        string parent=Parent(S(n,"name"));return parent==""||Node(list,parent) is not JObject p||Visible(list,p);
    }
    Rect HitRect(JToken h)
    {
        var r=RectOf(h["r"]);if(phone!="")return r;
        if(room!=""&&Has(S(h,"space"),"panorama","room_world")){
            var n=Node(nodes,backdrop);if(n!=null){var m=World(nodes,n,true);var a=m.MultiplyPoint3x4(new Vector3(r.xMin,r.yMin));var b=m.MultiplyPoint3x4(new Vector3(r.xMax,r.yMax));return Rect.MinMaxRect(Mathf.Min(a.x,b.x),Mathf.Min(a.y,b.y),Mathf.Max(a.x,b.x),Mathf.Max(a.y,b.y));}
        }
        if(room=="kitchen"&&!S(h,"label").StartsWith("mobile")&&Action(h,"MOUSE_ENTER")==null&&S(Action(h),"type")!="OVERLAY")r.x+=authoredOrigin-cameraX;
        return r;
    }
    static readonly Vector2[] DeskShape={new(15,220),new(20,74),new(59,51),new(235,55),new(239,14),new(375,10),new(378,48),new(444,77),new(449,226),new(432,233),new(383,199),new(385,148),new(375,148),new(372,244),new(258,244),new(256,150),new(83,150),new(76,196),new(33,222)};
    bool PointerHits(JToken h,Vector2 point)
    {
        var r=HitRect(h);if(!r.Contains(point))return false;
        if(S(h,"shape")!="desk")return true;
        var q=point-r.position;bool inside=false;
        for(int i=0,j=DeskShape.Length-1;i<DeskShape.Length;j=i++){
            var a=DeskShape[i];var b=DeskShape[j];
            if((a.y>q.y)!=(b.y>q.y)&&q.x<(b.x-a.x)*(q.y-a.y)/(b.y-a.y)+a.x)inside=!inside;
        }
        return inside;
    }
    JArray ActiveHits => phone!=""?phoneHits:hits;
    JArray ActiveNodes => phone!=""?phoneNodes:nodes;
    void ClearHighlight()
    {
        if(highlighted!=null){
            foreach(var s in Arr(highlighted,"normal"))if(Node(ActiveNodes,(string)s) is JObject n)n["visible"]=true;
            foreach(var s in Arr(highlighted,"hover"))if(Node(ActiveNodes,(string)s) is JObject n)n["visible"]=false;
        }
        highlighted=null;
    }
    void Highlight(JObject h)
    {
        if(ReferenceEquals(h,highlighted))return;ClearHighlight();highlighted=h;if(h==null)return;
        foreach(var s in Arr(h,"normal"))if(Node(ActiveNodes,(string)s) is JObject n)n["visible"]=false;
        foreach(var s in Arr(h,"hover"))if(Node(ActiveNodes,(string)s) is JObject n)n["visible"]=true;
    }
    void MovePointer(Vector2 pos)
    {
        if(modal!=""||pending!=null||crossing>=0||intro)return;
        if(phone=="")while(previews.Count>0&&!previews.Peek().rect.Contains(pos)){var p=previews.Pop();Show(p.id,.12f);}
        var point=phone!=""?pos-phoneOrigin:pos;JObject over=null;
        foreach(var h in ActiveHits.OfType<JObject>().Reverse()){
            if(!PointerHits(h,point))continue;
            if(S(Action(h),"type")=="OVERLAY")break;
            if(over==null&&Arr(h,"hover").Count>0){over=h;if(S(h,"shape")=="desk")break;}
            if(phone==""){
                var pan=Action(h,"MOUSE_ENTER","NAVIGATE");
                // With a walking camera, an edge is not a request to teleport Arthur.
                if(pan!=null&&S(pan,"to")!=shown&&(room==""||room=="living_room")){Go(S(pan,"to"),F(pan,"time"));return;}
                var prev=Action(h,"ON_HOVER","NAVIGATE");
                if(prev!=null&&S(prev,"to")!=shown){previews.Push((shown,HitRect(h)));Show(S(prev,"to"),F(prev,"time"));return;}
            }
        }
        Highlight(over);
    }
    void Click(Vector2 p)
    {
        pending=null;targetX=worldX;
        if(phone!=""&&new Rect(1689,850,231,230).Contains(p)){ClosePhone();return;}
        var point=phone!=""?p-phoneOrigin:p;
        foreach(var h in ActiveHits.OfType<JObject>().Reverse()){
            if(!PointerHits(h,point))continue;
            var a=Action(h);if(a!=null){Interact(a,h);return;}
        }
        if(phone!=""){if(!new Rect(0,97,632,1581).Contains(point))ClosePhone();return;}
        string before=shown;MovePointer(p);
        if(shown!=before){
            foreach(var h in hits.OfType<JObject>().Reverse())if(PointerHits(h,p)&&Action(h) is JObject a){Interact(a,h);return;}
        }else if(room!=""&&p.y>=790&&p.y<=1080)targetX=ClampX(p.x+cameraX);
    }
    JObject NearbyDoor()
    {
        if(room==""||phone!=""||modal!=""||crossing>=0)return null;
        foreach(var h in hits.OfType<JObject>().Where(h=>B(h,"door"))){var r=HitRect(h);if(worldX-cameraX>=r.xMin-18&&worldX-cameraX<=r.xMax+18)return h;}
        return null;
    }
    void Interact(JObject a,JObject h)
    {
        keyboardApproach=false;
        if(!B(h,"approach")||room==""){Dispatch(a,h);return;}
        contact=HitRect(h);contact.x+=cameraX;
        if(Has(S(a,"to"),"428:44","569:241","586:357","569:219",FridgeTwo,"569:221","472:12")){
            contact.y=817;
            if(Has(S(a,"to"),"569:221","472:12")){contact.x=contact.center.x-90;contact.width=180;}
        }
        pending=Clone(a);if(B(h,"door")&&door&&S(a,"to")=="596:209")pending["to"]="601:309";
        targetX=ClampX(contact.center.x);
    }
    void Dispatch(JObject a,JObject h=null)
    {
        if(a==null)return;string id=S(a,"to");
        switch(S(a,"type")){
            case "LAPTOP_NOTE":
                var n=Node(nodes,"BandNote");if(n==null)n=Node(nodes,"Desktop/BandNote");
                if(n!=null){
                    bool show=!B(n,"visible",true);n["visible"]=show;
                    var folder=Node(nodes,"MusicFolder")??Node(nodes,"Desktop/MusicFolder");if(folder!=null)folder["visible"]=!show;
                    if(h!=null)h["r"]=show?new JArray(482,310,848,332):new JArray(475,310,330,90);
                }break;
            case "OVERLAY":
                if(id==PhoneOne&&day==2)id=PhoneTwo;
                var r=HitRect(h);var o=a["offset"];phoneOrigin=r.position+new Vector2(N(o,0,-632),N(o,1,-943));OpenPhone(id);break;
            case "PHONE":OpenPhone(id);break;
            case "NAVIGATE":
                if(id=="@settings"){modal="settings";OverlayAudio();return;}
                if(id=="@quit"){Application.Quit();return;}
                if(id=="@continue"){Continue();return;}
                if(id==DayOne){if(ReadSave()==null)NewGame();else{modal="new_game";OverlayAudio();}return;}
                if(id=="572:269"&&day==2)id="586:345";
                else if(id=="569:237"&&(key||door))id=beer?"569:229":"569:231";
                else if(id=="472:12"&&medicine)id="478:5";
                else if(id=="596:209"&&door)id="601:292";
                else if(id=="596:209"&&!key)id="596:178";
                else if(id==Bedroom&&day==2)id="586:368";
                else if(day==2&&Has(shown,Key,Beer)&&Has(id,"569:231","569:229"))id=FridgeTwo;
                else if(id==Key&&(key||door))id=day==1?"569:231":FridgeTwo;
                else if(id==Beer&&beer)id="569:229";
                Go(id,F(a,"time"));break;
        }
    }
    void OpenPhone(string id)
    {
        ClearHighlight();phone=id;phoneNodes=LoadScene(id);phoneHits=CloneArray(Data(id)["hits"]);
        if(Has(id,"560:524","586:277")){
            foreach(var n in phoneNodes.OfType<JObject>())if(Has(Path.GetFileName(S(n,"tex")).Split('_')[0],"key","beer"))n["visible"]=false;
            foreach(var n in LoadScene("586:277").OfType<JObject>()){
                string p=Path.GetFileName(S(n,"tex"));
                if((key&&p.StartsWith("key_"))||(beer&&p.StartsWith("beer_"))){var copy=Clone(n);copy["name"]=S(n,"name")+"_item";copy["visible"]=true;phoneNodes.Add(copy);}
            }
        }
        if(id=="560:678"){
            if(desk&&Node(phoneNodes,"look_around_the_room_6") is JObject d)d["overrideText"]="Desk inspected";
            if((medicine||declined)&&Node(phoneNodes,"take_antidepressants_7") is JObject m)m["overrideText"]=medicine?"Medicine taken":"Medicine postponed";
        }
        if(id=="586:300"&&Node(phoneNodes,"find_a_key_living_room_6") is JObject goal){
            goal["overrideText"]=door?"Completed: Living room unlocked":key?"Key found. Unlock the living room.":"Find the living room key";
            if(medicine||declined){var note=Clone(goal);note["name"]="MedicineNote";note["matrix"][5]=N(note["matrix"],5)+105;note["overrideText"]=medicine?"Day 1: Medicine taken":"Day 1: Medicine postponed";phoneNodes.Add(note);}
        }
        OverlayAudio();
    }
    void ClosePhone()
    {
        if(phone!="")ClearHighlight();phone="";phoneNodes=null;phoneHits=null;OverlayAudio();
    }
    bool Back()
    {
        if(phone!=""){ClosePhone();return true;}
        if(Has(shown,Key,Beer)){Go(day==2?"586:345":"572:269");return true;}
        if(shown=="428:44"){Go("laptop:desktop");return true;}
        foreach(var id in new[]{shown}.Concat(previews.Select(p=>p.id))){
            var h=Arr(Data(id),"hits").OfType<JObject>().FirstOrDefault(h=>S(h,"label")=="Group 3"&&Action(h)!=null);
            if(h!=null){Dispatch(Action(h),h);return true;}
        }
        return false;
    }
    bool Dialogue()
    {
        var h=hits.OfType<JObject>().FirstOrDefault(h=>S(h,"label")=="arrow 2"&&Action(h)!=null);
        if(h==null)return false;Dispatch(Action(h),h);return true;
    }
    void Use()
    {
        if(shown=="596:209"){
            var h=hits.OfType<JObject>().FirstOrDefault(h=>S(Action(h),"to")==UseKey);
            if(h!=null){Dispatch(Action(h),h);return;}
        }
        if(Has(shown,"601:266","601:279")&&Dialogue())return;
        if(NearbyDoor() is JObject d){Interact(Action(d),d);keyboardApproach=true;}
    }
    void NewGame()
    {
        modal="";day=1;key=beer=door=medicine=declined=desk=false;positions.Clear();room="";Go(DayOne);OverlayAudio();
    }
    void Save()
    {
        try{
            if(room!="")positions[room]=worldX;
            var data=new JObject{["version"]=1,["screen"]=current,["day"]=day,["key"]=key,["beer"]=beer,["door"]=door,["medicine"]=medicine,["declined"]=declined,["desk"]=desk,["positions"]=JObject.FromObject(positions)};
            Directory.CreateDirectory(Application.persistentDataPath);string tmp=Slot+".tmp";File.WriteAllText(tmp,data.ToString());if(File.Exists(Slot))File.Replace(tmp,Slot,null);else File.Move(tmp,Slot);
        }catch(Exception e){Debug.LogWarning("Save: "+e.Message);}
    }
    JObject ReadSave()
    {
        try{if(!File.Exists(Slot))return null;var d=JObject.Parse(File.ReadAllText(Slot));return F(d,"version")==1&&S(d,"screen")!=Menu&&Data(S(d,"screen"))!=null&&Has(S(d,"day"),"1","2")?d:null;}catch{return null;}
    }
    void Continue()
    {
        var d=ReadSave();if(d==null)return;
        positions=d["positions"]?.ToObject<Dictionary<string,float>>()??new();room="";day=(int)F(d,"day",1);key=B(d,"key");beer=B(d,"beer");door=B(d,"door");medicine=B(d,"medicine");declined=B(d,"declined");desk=B(d,"desk");modal="";Go(S(d,"screen"));
    }
    void ChangeSound(string previous,string id)
    {
        string next=id==Menu?"theme":Has(id,DayOne,"574:88",DayTwo,"584:268")||Smoke.Contains(id)?"":day==2?"nocturne":medicine?"relief":"unease";
        if(next!=bedName){
            if(bed.isPlaying){tail.clip=bed.clip;tail.time=bed.time;tail.volume=bed.volume;tail.Play();}
            bed.Stop();bedName=next;bedMix=0;
            if(next!=""){bed.clip=Clip(next);bed.volume=next=="theme"?.126f:0;if(bed.clip)bed.Play();}
        }
        if(previous==id)return;
        string cue=Cues.TryGetValue(id,out var c)?c:"";
        if((previous=="569:219"&&Fridge.Contains(id))||(id==FridgeTwo&&!Fridge.Contains(previous)))cue="fridge_open";
        else if(Fridge.Contains(previous)&&Has(id,"572:269","586:345"))cue="fridge_shut";
        else if(id=="601:292"&&previous!="601:279")cue="";
        if(cue!=""){effect.clip=Clip(cue);effect.volume=Has(id,DayOne,DayTwo)?.63f:1;if(effect.clip)effect.Play();}
        else if(Has(previous,"574:88","584:268")||Smoke.Contains(previous)||id==Menu)effect.Stop();
    }
    void OverlayAudio()
    {
        if(!bed)return;
        bool freeze=modal!=""&&bedName!="theme";
        foreach(var a in new[]{bed,tail,effect,foot,pulse})if(freeze)a.Pause();else a.UnPause();
        if(Has(phone,"560:642","586:285")){if(!pulse.isPlaying&&pulse.clip)pulse.Play();}else pulse.Stop();
    }
    Vector2 Mouse()
    {
        float s=Mathf.Min(Screen.width/1920f,Screen.height/1080f);
        return new Vector2((Input.mousePosition.x-(Screen.width-1920*s)/2)/s,(Screen.height-Input.mousePosition.y-(Screen.height-1080*s)/2)/s);
    }
    void Update()
    {
        if(error!="")return;
        float dt=Time.unscaledDeltaTime;
        if(intro){
            introClock+=dt;
            if(Input.GetKeyDown(KeyCode.Escape)||Input.GetKeyDown(KeyCode.Space)||Input.GetKeyDown(KeyCode.Return)||(introClock>.85f&&Input.GetMouseButtonDown(0))||introClock>=14.8f)EndIntro();
            return;
        }
        if(nodes==null)return;
        if(crossing>=0){
            crossing+=dt;
            if(destination!=""&&crossing>=.5f){
                if(destination=="601:309")positions["living_room"]=300;
                else if(Has(destination,"572:269","586:345"))positions["kitchen"]=1850;
                else positions["bedroom"]=room=="living_room"?2260:320;
                string d=destination;destination="";room="";Go(d);crossing=.5f;
            }
            if(crossing>=1.26f)crossing=-1;
            return;
        }
        if(Input.GetKeyDown(KeyCode.Escape)){
            if(modal!=""){modal="";OverlayAudio();}
            else if(phone!="")ClosePhone();
            else if(shown!=Menu&&!Back()){modal="pause";OverlayAudio();}
            return;
        }
        if(modal!="")return;
        bedMix=Mathf.MoveTowards(bedMix,1,dt/.85f);if(bedName!="theme")bed.volume=.79f*bedMix;
        if(tail.isPlaying){tail.volume=Mathf.MoveTowards(tail.volume,0,dt/.85f);if(tail.volume<=0)tail.Stop();}
        var mouse=Mouse();
        if(shown==Menu){
            var g=Vector2.ClampMagnitude(new Vector2((mouse.x-1485)/730,(mouse.y-590)/450),1);
            var dest=Vector2.Scale(g,new Vector2(45,18));gaze=reduced?dest:Vector2.Lerp(gaze,dest,1-Mathf.Exp(-12*dt));
        }
        if(phone==""){
            if(Input.GetKeyDown(KeyCode.F)||Input.GetKeyDown(KeyCode.DownArrow)){if(Back())return;pending=null;targetX=worldX;}
            if(Input.GetKeyDown(KeyCode.E)||Input.GetKeyDown(KeyCode.UpArrow)){Use();return;}
            if(Input.GetKeyDown(KeyCode.Space)&&Dialogue())return;
            if((Input.GetKeyDown(KeyCode.Space)||Input.GetKeyDown(KeyCode.Return))&&Data(shown)["timer"] is JObject a&&Mathf.Approximately(curtain,curtainTarget)){Dispatch(a);return;}
        }
        if(room!=""&&phone==""){
            int dir=(Input.GetKey(KeyCode.D)||Input.GetKey(KeyCode.RightArrow)?1:0)-(Input.GetKey(KeyCode.A)||Input.GetKey(KeyCode.LeftArrow)?1:0);
            if(dir!=0&&!(pending!=null&&keyboardApproach)){pending=null;targetX=ClampX(worldX+dir*460);}
            float prev=worldX;float sign=Mathf.Sign(targetX-worldX);worldX=Mathf.MoveTowards(worldX,targetX,460*dt);
            bool walking=Mathf.Abs(worldX-prev)>.01f;if(walking)facing=sign;
            if(dir!=0&&pending==null)targetX=worldX;
            cameraX=Mathf.Lerp(cameraX,CameraTarget(),1-Mathf.Exp(-5*dt));ClampRoomCamera();positions[room]=worldX;
            if(walking){stepClock+=dt;if(stepClock>=.42f){stepClock=0;foot.PlayOneShot(Clip("step"+(stepIndex++%4)));}}
            else stepClock=0;
            animClock+=dt;
            if(pending!=null&&new Rect(worldX-18,817,36,100).Overlaps(contact)){
                var action=pending;pending=null;targetX=worldX;
                if(CrossRooms.Contains(S(action,"to"))){destination=S(action,"to");crossing=0;ClearHighlight();return;}
                Dispatch(action);return;
            }
        }
        curtain=Mathf.MoveTowards(curtain,curtainTarget,dt/.76f);fade=Mathf.Max(0,fade-dt);
        if(timer>=0&&phone==""){
            timer-=dt;if(timer<=0){timer=-1;Dispatch(Data(shown)["timer"] as JObject);return;}
        }
        if((mouse-lastMouse).sqrMagnitude>.1f){lastMouse=mouse;MovePointer(mouse);}
        if(Input.GetMouseButtonDown(0)&&new Rect(0,0,1920,1080).Contains(mouse))Click(mouse);
    }
    bool DarkVeil => day==1&&!medicine&&!Has(shown,Menu,DayOne,"574:88","574:159");
    bool SmokeVeil => Has(shown,"574:182","574:194","574:202");
    static bool Ready(RenderTexture rt) => rt && rt.IsCreated();
    static void BlitPreservingTarget(Texture source,RenderTexture destination,Material material)
    {
        var previous=RenderTexture.active;
        bool srgb=GL.sRGBWrite;
        try { Graphics.Blit(source,destination,material); }
        finally { RenderTexture.active=previous; GL.sRGBWrite=srgb; }
    }
    void LateUpdate()
    {
        // Never change the render target during IMGUI composition.
        if(intro||nodes==null||error!=""||EffectsDisabled)return;
        var previous=RenderTexture.active;
        bool srgb=GL.sRGBWrite;
        try{
            if(curtainMaterial){
                var layer=nodes.OfType<JObject>().FirstOrDefault(n=>S(n,"name").StartsWith("kuhnya_sceny_sh_torva_")&&Visible(nodes,n));
                var source=Tex(S(layer,"tex"));
                if(source){
                    if(!curtainTexture||curtainTexture.width!=source.width||curtainTexture.height!=source.height){
                        if(curtainTexture){curtainTexture.Release();Destroy(curtainTexture);}
                        curtainTexture=new RenderTexture(source.width,source.height,0,RenderTextureFormat.ARGB32);
                        lastCurtain=-1;
                    }
                    if(!curtainTexture.IsCreated()){curtainTexture.Create();lastCurtain=-1;}
                    if(Ready(curtainTexture)&&(lastCurtain!=curtain||lastCurtainSource!=source)){
                        curtainMaterial.SetFloat("_Gathered",curtain);
                        BlitPreservingTarget(source,curtainTexture,curtainMaterial);
                        lastCurtain=curtain;lastCurtainSource=source;
                    }
                }
            }
            if(nightmareMaterial&&(DarkVeil||SmokeVeil)){
                if(!nightmareTexture)nightmareTexture=new RenderTexture(1920,1080,0,RenderTextureFormat.ARGB32);
                if(!nightmareTexture.IsCreated()){nightmareTexture.Create();lastNightFrame=-1;}
                int mode=SmokeVeil?1:0;
                int tick=reduced?0:Mathf.FloorToInt(Time.unscaledTime*12);
                if(Ready(nightmareTexture)&&(lastNightFrame!=tick||lastNightMode!=mode||lastNightReduced!=reduced)){
                    nightmareMaterial.SetFloat("_Density",SmokeVeil?.11f:.065f);
                    nightmareMaterial.SetFloat("_Shade",SmokeVeil?.10f:.27f);
                    nightmareMaterial.SetFloat("_Flicker",reduced?0:1);
                    BlitPreservingTarget(Texture2D.whiteTexture,nightmareTexture,nightmareMaterial);
                    lastNightFrame=tick;lastNightMode=mode;lastNightReduced=reduced;
                }
            }
        }catch(Exception ex){
            lastCurtain=-1;lastNightFrame=-1;
            if(!effectFailureLogged){effectFailureLogged=true;Debug.LogWarning("Ala effects fallback: "+ex.Message);}
        }finally{RenderTexture.active=previous;GL.sRGBWrite=srgb;}
    }
    // IMGUI clips local rectangles before applying some GUI matrices. A panoramic
    // image can therefore lose its right-hand part when its origin is negative.
    // Axis-aligned layers are projected and clipped explicitly in screen pixels,
    // with an equivalent crop of the UVs. Mirrored sprites retain their UV order.
    static bool ProjectClipped(Rect local,Rect source,Matrix4x4 matrix,Rect clip,out Rect dst,out Rect uv)
    {
        dst=default;uv=default;
        if(local.width<=0||local.height<=0)return false;
        Vector3 p=matrix.MultiplyPoint3x4(new Vector3(local.xMin,local.yMin,0));
        Vector3 q=matrix.MultiplyPoint3x4(new Vector3(local.xMax,local.yMax,0));
        float left=Mathf.Min(p.x,q.x),right=Mathf.Max(p.x,q.x);
        float top=Mathf.Min(p.y,q.y),bottom=Mathf.Max(p.y,q.y);
        float width=right-left,height=bottom-top;
        if(width<.0001f||height<.0001f)return false;
        float x0=Mathf.Max(left,clip.xMin),x1=Mathf.Min(right,clip.xMax);
        float y0=Mathf.Max(top,clip.yMin),y1=Mathf.Min(bottom,clip.yMax);
        if(x1<=x0||y1<=y0)return false;
        float u0=p.x<=q.x?source.x:source.x+source.width;
        float u1=p.x<=q.x?source.x+source.width:source.x;
        float vt=p.y<=q.y?source.y+source.height:source.y;
        float vb=p.y<=q.y?source.y:source.y+source.height;
        float ul=Mathf.LerpUnclamped(u0,u1,(x0-left)/width);
        float ur=Mathf.LerpUnclamped(u0,u1,(x1-left)/width);
        float vu=Mathf.LerpUnclamped(vt,vb,(y0-top)/height);
        float vl=Mathf.LerpUnclamped(vt,vb,(y1-top)/height);
        dst=Rect.MinMaxRect(x0,y0,x1,y1);
        uv=new Rect(ul,vl,ur-ul,vu-vl);
        return true;
    }
    void DrawTex(Texture tex,Rect r,Rect uv,Color color)
    {
        if(!tex||Event.current.type!=EventType.Repaint)return;
        var old=GUI.color;var matrix=GUI.matrix;
        try{
            GUI.color=color;
            if(Mathf.Abs(matrix.m01)<.00001f&&Mathf.Abs(matrix.m10)<.00001f){
                if(!ProjectClipped(r,uv,matrix,renderViewport,out var dst,out var crop))return;
                GUI.matrix=Identity;
                GUI.DrawTextureWithTexCoords(dst,tex,crop,true);
            }else{
                GUI.DrawTextureWithTexCoords(r,tex,uv,true);
            }
        }finally{GUI.matrix=matrix;GUI.color=old;}
    }
    void Solid(Rect rect,Color color)=>DrawTex(Texture2D.whiteTexture,rect,new Rect(0,0,1,1),color);
    GUIStyle Style(string font,float size,Color color)
    {
        var s=new GUIStyle(GUI.skin.label){font=FontAt(font),fontSize=Mathf.RoundToInt(size),wordWrap=true,alignment=TextAnchor.UpperLeft};s.normal.textColor=color;return s;
    }
    JObject Frame(JObject animation,float time)
    {
        var f=Arr(animation,"frames");if(f.Count==0)return null;
        float total=f.Sum(x=>F(x,"seconds",.1f));if(total<=0)return f[0] as JObject;
        time=B(animation,"loop",true)?Mathf.Repeat(time,total):Mathf.Min(time,total-.0001f);
        foreach(var frame in f){time-=F(frame,"seconds",.1f);if(time<0)return frame as JObject;}return f.Last as JObject;
    }
    void RenderNode(JArray list,JObject n,Matrix4x4 basis,bool stage,Color tint)
    {
        if(!Visible(list,n))return;
        string name=S(n,"name"),p=S(n,"tex");var region=n["region"];
        if(stage&&phone!=""&&(p==ClosedPhone||name.StartsWith("ikonka_")||p.Contains("ramka_dialoga")||name.StartsWith("arrow_")||n["text"]!=null))return;
        if(n["animation"] is JObject anim){var f=Frame(anim,reduced?0:Time.unscaledTime);p=S(f,"tex");region=f?["region"];}
        GUI.matrix=basis*World(list,n,stage);
        if(n["overrideText"]!=null){
            var style=Style(S(n,"font","fonts/dialogue_light"),F(n,"size",28),Col(n["ink"],Color.white)*tint);
            GUI.Label(new Rect(0,0,F(n,"width",1045),500),S(n,"overrideText"),style);return;
        }
        if(stage&&name.StartsWith("arrow_")&&Tex("art/navigation_arrow.png"))p="art/navigation_arrow.png";
        var tex=Tex(p);if(!tex)return;
        var crop=region==null?new Rect(0,0,tex.width,tex.height):RectOf(region);
        var offset=n["offset"];
        float w=n["drawSize"]!=null?N(n["drawSize"],0):crop.width,h=n["drawSize"]!=null?N(n["drawSize"],1):crop.height;
        var r=new Rect(N(offset,0),N(offset,1),w,h);
        if(B(n,"centered",true)){r.x-=w/2;r.y-=h/2;}
        if(stage&&name.StartsWith("kuhnya_sceny_sh_torva_")){
            // Only sample a completed effect texture; never render it inside OnGUI.
            if(!EffectsDisabled&&Ready(curtainTexture)&&lastCurtainSource==tex&&lastCurtain>=0){
                r.width=tex.width;r.height=tex.height;
                DrawTex(curtainTexture,r,new Rect(0,0,1,1),tint);return;
            }
            // Keep the drapes moving even if the graphics effect is unavailable.
            r.width*=Mathf.Lerp(1,.33f,curtain);
        }
        if(stage&&name.StartsWith("rectangle_34_")&&day==2)tint*=new Color(.75f,.5f,.85f,1);
        var uv=new Rect(crop.x/tex.width,1-(crop.y+crop.height)/tex.height,crop.width/tex.width,crop.height/tex.height);
        DrawTex(tex,r,uv,Col(n["color"],Color.white)*tint);
    }
    void RenderArthur(Matrix4x4 basis,Color tint)
    {
        if(room=="")return;
        bool walking=Mathf.Abs(targetX-worldX)>.5f||(Input.GetKey(KeyCode.A)||Input.GetKey(KeyCode.D)||Input.GetKey(KeyCode.LeftArrow)||Input.GetKey(KeyCode.RightArrow))&&phone==""&&modal=="";
        string clip=walking?(facing<0?"walk_left":"walk_right"):"idle";
        var anim=animations["art/arthur/arthur.tres"]?[clip] as JObject;
        if(anim==null)return;var f=Frame(anim,animClock);var tex=Tex(S(f,"tex"));if(!tex)return;
        var crop=RectOf(f["region"]);GUI.matrix=basis;
        float s=.88f*.90f;var r=new Rect(worldX-cameraX-192*s,917-739*s,crop.width*s,crop.height*s);
        DrawTex(tex,r,new Rect(crop.x/tex.width,1-(crop.y+crop.height)/tex.height,crop.width/tex.width,crop.height/tex.height),tint);
    }
    void RenderStage(Matrix4x4 basis)
    {
        Color tint=phone!=""?new Color(.48f,.48f,.48f,1):Color.white;bool drawn=false;
        bool hasDesk=Node(nodes,"Panorama/DeskOutline")!=null;
        foreach(var n in nodes.OfType<JObject>()){
            RenderNode(nodes,n,basis,true,tint);
            string name=S(n,"name");
            if(!drawn&&room!=""&&((name==backdrop&&!hasDesk)||(name=="Panorama/DeskOutline/InspectEye/Pupil"&&hasDesk))){RenderArthur(basis,tint);drawn=true;}
        }
        if(!drawn)RenderArthur(basis,tint);
        GUI.matrix=basis;
        bool dark=DarkVeil,smoke=SmokeVeil;
        if(dark||smoke){
            if(!EffectsDisabled&&Ready(nightmareTexture)&&lastNightFrame>=0)
                DrawTex(nightmareTexture,new Rect(0,0,1920,1080),new Rect(0,0,1,1),Color.white);
            else Solid(new Rect(0,0,1920,1080),new Color(.015f,.005f,.035f,dark?.16f:.1f));
        }
        if(phone==""){
            foreach(var h in hits.Where(h=>S(h,"label")=="Group 3"&&Action(h)!=null)){
                var arrow=Tex("art/navigation_arrow.png");var r=HitRect(h);if(arrow)DrawTex(arrow,new Rect(r.center.x-25,r.center.y-25,50,50),new Rect(0,0,1,1),Color.white);
            }
            if(pending==null&&NearbyDoor() is JObject d){var r=HitRect(d);GUI.Label(new Rect(r.center.x-30,Mathf.Max(10,r.y-35),100,45),"[ E ]",Style("fonts/dialogue_light",34,Color.white));}
        }
    }
    void RenderPhone(Matrix4x4 basis)
    {
        var b=basis*Matrix4x4.Translate(phoneOrigin);
        foreach(var n in phoneNodes.OfType<JObject>())RenderNode(phoneNodes,n,b,false,Color.white);
        foreach(var n in nodes.OfType<JObject>().Where(n=>S(n,"tex")==ClosedPhone)){
            var copy=Clone(n);copy["tex"]=OpenPhoneTexture;RenderNode(nodes,copy,basis,true,Color.white);
        }
    }
    bool PanelButton(string caption,float y)
    {
        var style=Style("fonts/ala_noctis_game_regular",56,new Color(.91f,.89f,.86f));style.normal.background=null;style.hover.textColor=new Color(.88f,.20f,.19f);style.active.textColor=style.hover.textColor;style.alignment=TextAnchor.MiddleLeft;
        return GUI.Button(new Rect(190,y,1040,82),caption,style);
    }
    void Panel()
    {
        Solid(new Rect(0,0,1920,1080),new Color(.012f,.012f,.014f,.92f));
        GUI.Label(new Rect(190,175,1100,140),modal=="settings"?"Settings":modal=="new_game"?"New game":"Paused",Style("fonts/ala_noctis_game_regular",108,new Color(.91f,.89f,.86f)));
        Solid(new Rect(190,335,1040,3),new Color(.88f,.20f,.19f));
        if(modal=="settings"){
            if(PanelButton("Fullscreen   "+(full?"On":"Off"),370)){
                full=!full;Screen.SetResolution(full?Display.main.systemWidth:1280,full?Display.main.systemHeight:720,full?FullScreenMode.FullScreenWindow:FullScreenMode.Windowed);PlayerPrefs.SetInt("AlaFullscreen",full?1:0);PlayerPrefs.Save();
            }
            if(PanelButton("Reduced motion   "+(reduced?"On":"Off"),466)){reduced=!reduced;PlayerPrefs.SetInt("AlaReduced",reduced?1:0);PlayerPrefs.Save();}
            if(current==Menu&&PanelButton("Replay intro",562)){modal="";OverlayAudio();PlayIntro();}
            if(PanelButton("Back",current==Menu?658:562)){modal=current==Menu?"":"pause";OverlayAudio();}
        }else if(modal=="new_game"){
            GUI.Label(new Rect(190,370,1040,65),"Start over? Your current progress will be replaced.",Style("fonts/dialogue_light",32,Color.white));
            if(PanelButton("New game",450))NewGame();
            if(PanelButton("Cancel",546)){modal="";OverlayAudio();}
        }else{
            if(PanelButton("Resume",370)){modal="";OverlayAudio();}
            if(PanelButton("Settings",466))modal="settings";
            if(PanelButton("Main menu",562)){modal="";Go(Menu);OverlayAudio();}
        }
    }
    void OnGUI()
    {
        if(error!=""){GUI.Label(new Rect(20,20,Screen.width-40,Screen.height-40),error);return;}
        bool repaint=Event.current.type==EventType.Repaint;
        if(!repaint&&modal=="")return;
        float s=Mathf.Min(Screen.width/1920f,Screen.height/1080f);
        var old=GUI.matrix;var oldColor=GUI.color;
        var screenRect=new Rect(0,0,Screen.width,Screen.height);
        float left=(Screen.width-1920*s)/2,top=(Screen.height-1080*s)/2;
        var viewport=new Rect(left,top,1920*s,1080*s);
        renderViewport=screenRect;
        GUI.matrix=Identity;GUI.color=Color.white;Solid(screenRect,Color.black);
        renderViewport=viewport;
        try{
        // Use the physical viewport directly instead of a clipping GUI group.
        var basis=Matrix4x4.TRS(new Vector3(left,top,0),Quaternion.identity,new Vector3(s,s,1));GUI.matrix=basis;
        if(intro){if(introTexture)DrawTex(introTexture,new Rect(0,0,1920,1080),new Rect(0,0,1,1),Color.white);}
        else if(nodes!=null){
            if(repaint){RenderStage(basis);if(phone!="")RenderPhone(basis);}
            GUI.matrix=basis;
            if(fade>0)Solid(new Rect(0,0,1920,1080),new Color(0,0,0,Mathf.Clamp01(fade/.6f)*.45f));
            if(crossing>=0){float a=crossing<.5f?Mathf.SmoothStep(0,1,crossing/.5f):1-Mathf.SmoothStep(0,1,Mathf.Clamp01((crossing-.66f)/.6f));Solid(new Rect(0,0,1920,1080),new Color(0,0,0,a));}
            if(modal!="")Panel();
        }
        }finally{
            GUI.matrix=Identity;renderViewport=screenRect;
            // Cover letterbox edges after rotated layers and labels are drawn.
            if(repaint){
                if(left>0){Solid(new Rect(0,0,left,Screen.height),Color.black);Solid(new Rect(viewport.xMax,0,left,Screen.height),Color.black);}
                if(top>0){Solid(new Rect(0,0,Screen.width,top),Color.black);Solid(new Rect(0,viewport.yMax,Screen.width,top),Color.black);}
            }
            GUI.matrix=old;GUI.color=oldColor;
        }
    }
    void OnDestroy(){foreach(var r in new[]{introTexture,curtainTexture,nightmareTexture})if(r){r.Release();Destroy(r);}if(curtainMaterial)Destroy(curtainMaterial);if(nightmareMaterial)Destroy(nightmareMaterial);}
}
