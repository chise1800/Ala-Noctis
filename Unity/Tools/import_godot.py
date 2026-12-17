"""Convert the checked-out Godot source into Unity-native imported media and a scene graph.
No Godot installation is required. Original files are read-only.
"""
import json, re, shutil, subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import resvg_py, imageio_ffmpeg

ROOT = Path(__file__).resolve().parents[2]
UNITY = ROOT / "Unity"
OUT = UNITY / "Assets/Resources/Ala"
OUT.mkdir(parents=True, exist_ok=True)
NUM = r"[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?"
def nums(s):
    return [float(x) for x in re.findall(NUM, s[s.find("(")+1:s.rfind(")")])]
def quoted(s):
    return json.loads(s.lstrip("&"))
def attrs(s):
    return dict(re.findall(r'(\w+)="([^"]*)"', s))
def ref(s):
    m = re.search(r'ExtResource\("([^"]+)"\)', s)
    return m.group(1) if m else None
def props(body):
    # Godot uses quoted multiline strings, including in the laptop note.
    out = {}
    matches = list(re.finditer(r"(?m)^([a-zA-Z_][\w/]*)\s*=\s*", body))
    for i,m in enumerate(matches):
        out[m[1]] = body[m.end():matches[i+1].start() if i+1<len(matches) else len(body)].strip()
    return out
def string(s):
    if s is None: return ""
    # Godot permits literal newlines inside strings.
    return json.loads(s.lstrip("&").replace("\n",r"\n").replace("\r",r"\r"))
def path(s):
    return s.removeprefix("res://")
def sections(p):
    t = p.read_text(encoding="utf-8-sig")
    matches = list(re.finditer(r"(?m)^\[(\w+)([^\n]*)\]\s*$",t))
    return [(m[1],attrs(m[2]),props(t[m.end():matches[i+1].start() if i+1<len(matches) else len(t)])) for i,m in enumerate(matches)]
def media(rel):
    src=ROOT/rel
    if not src.is_file(): raise FileNotFoundError(src)
    suffix=src.suffix.lower()
    if suffix in (".ttf",".otf",".ogg",".wav",".mp3"):
        dest=OUT/rel
        dest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(src,dest)
        return str(Path(rel).with_suffix("")).replace("\\","/")
    dest=OUT/(rel+".png")
    dest.parent.mkdir(parents=True,exist_ok=True)
    if suffix==".svg":
        dest.write_bytes(resvg_py.svg_to_bytes(svg_path=str(src)))
    else:
        with Image.open(src) as im: im.convert("RGBA").save(dest)
    return rel
for folder in ("art","fonts","audio"):
    for p in (ROOT/folder).rglob("*"):
        if p.suffix.lower() in (".png",".jpg",".jpeg",".webp",".svg",".ttf",".otf",".ogg",".wav",".mp3"):
            media(p.relative_to(ROOT).as_posix())
def clips(rel):
    sec=sections(ROOT/rel)
    ext={a["id"]:path(a["path"]) for k,a,p in sec if k=="ext_resource"}
    atlas={}
    for k,a,p in sec:
        if k=="sub_resource" and a.get("type")=="AtlasTexture":
            atlas[a["id"]]={"tex":ext[ref(p["atlas"])],"region":nums(p["region"])}
    result={}
    for k,a,p in sec:
        if k!="resource": continue
        s=p["animations"]
            # The outer dictionaries contain nested frame dictionaries. Split by balanced braces.
        depth=0; start=0
        for i,c in enumerate(s):
            if c=="{":
                if depth==0: start=i
                depth+=1
            if c=="}":
                depth-=1
                if depth!=0: continue
                block=s[start:i+1]
                name=re.search(r'"name":\s*&?"([^"]+)"',block)[1]
                speed=float(re.search(r'"speed":\s*('+NUM+')',block)[1])
                frames=[]
                for frame in re.finditer(r'\{\s*"duration":\s*('+NUM+r'),\s*"texture":\s*(ExtResource|SubResource)\("([^"]+)"\)\s*\}',block):
                    data=dict(atlas[frame[3]]) if frame[2]=="SubResource" else {"tex":ext[frame[3]]}
                    data["seconds"]=float(frame[1])/speed
                    frames.append(data)
                if not frames: raise ValueError(f"No frames {rel} {name}")
                result[name]={"frames":frames,"loop":bool(re.search(r'"loop":\s*true',block))}
    return result
animations={p.relative_to(ROOT).as_posix():clips(p.relative_to(ROOT).as_posix()) for p in (ROOT/"art").rglob("*.tres") if "SpriteFrames" in p.read_text(encoding="utf-8")[:100]}
def matrix(p):
    if "transform" in p: return nums(p["transform"])
    import math
    x,y=nums(p.get("position","Vector2(0,0)"))
    sx,sy=nums(p.get("scale","Vector2(1,1)"))
    angle=float(p.get("rotation","0"))
    return [math.cos(angle)*sx,math.sin(angle)*sx,-math.sin(angle)*sy,math.cos(angle)*sy,x,y]
def render_text(p,ext,uid):
    text=string(p.get("text"))
    font=ext.get(ref(p.get("font",p.get("theme_override_fonts/font",""))),"fonts/dialogue_light.ttf")
    size=float(p.get("type_size",p.get("theme_override_font_sizes/font_size","28")))
    ink=nums(p.get("ink",p.get("theme_override_colors/font_color","Color(1,1,1,1)")))
    glyphs=nums(p["glyph_layout"]) if "glyph_layout" in p else []
    rgba=tuple(round(max(0,min(1,c))*255) for c in ink)
    scale=2
    # Draw using authored glyph baselines; preserve exact positions rather than reflow.
    im=Image.new("RGBA",(max(1920,round(float(p.get("line_width","1100"))+size*3))*scale,1080*scale))
    d=ImageDraw.Draw(im)
    if glyphs and text==string(p.get("design_text")):
        for i in range(0,len(glyphs),4):
            cp,x,y,z=glyphs[i:i+4]
            f=ImageFont.truetype(str(ROOT/font),max(1,round(z*scale)))
            d.text((x*scale,y*scale),chr(int(cp)),font=f,fill=rgba,anchor="ls")
    else:
        f=ImageFont.truetype(str(ROOT/font),max(1,round(size*scale)))
        d.multiline_text((0,0),text,font=f,fill=rgba,spacing=round(size*.2*scale))
    box=im.getbbox()
    result={"text":text,"font":str(Path(font).with_suffix("")).replace("\\","/"),"size":size,"ink":ink,"width":float(p.get("line_width","1100"))}
    if box:
        name="lettering/"+uid
        dest=OUT/(name+".png")
        dest.parent.mkdir(parents=True,exist_ok=True)
        im.crop((0,0,box[2],box[3])).save(dest)
        result.update(tex=name,drawSize=[box[2]/scale,box[3]/scale])
    return result

warnings=set()
def graph(rel, prefix="", root_override=None, stack=()):
    if rel in stack: raise ValueError(f"Cyclic scene {rel}")
    sec=sections(ROOT/rel)
    ext={a["id"]:path(a["path"]) for k,a,p in sec if k=="ext_resource"}
    out=[]
    for k,a,p in sec:
        if k!="node": continue
        root="parent" not in a
        if root and root_override is None: continue
        parent=prefix if root else (prefix if a["parent"]=="." else "/".join(filter(None,[prefix,a["parent"]])))
        name=root_override[0] if root else "/".join(filter(None,[parent,a["name"]]))
        if root:
            # Resolve resource IDs before merging instance overrides; IDs are file-local.
            source_ext=ext
            for key,value in root_override[1].items():
                rid=ref(value)
                if rid is not None:
                    mapped="__override_"+rid
                    ext={**ext,mapped:root_override[2][rid]}
                    value=value.replace('"'+rid+'"','"'+mapped+'"')
                p={**p,key:value}
        typ=a.get("type","Node2D")
        n={"name":name,"kind":typ,"matrix":matrix(p),"visible":p.get("visible","true")!="false","centered":p.get("centered","true")=="true"}
        if "offset" in p: n["offset"]=nums(p["offset"])
        if "modulate" in p: n["color"]=nums(p["modulate"])
        if "texture" in p: n["tex"]=ext[ref(p["texture"])]
        if p.get("region_enabled")=="true": n["region"]=nums(p["region_rect"])
        if "sprite_frames" in p:
            n["animation"]=animations[ext[ref(p["sprite_frames"])]][string(p.get("animation",p.get("autoplay",'&"inspect"')))]
        if typ in ("Polygon2D","ColorRect"):
            if typ=="Polygon2D": n["polygon"]=nums(p["polygon"])
            else:
                x=float(p.get("offset_left","0")); y=float(p.get("offset_top","0")); w=float(p.get("offset_right","0"))-x; h=float(p.get("offset_bottom","0"))-y
                n["polygon"]=[0,0,w,0,w,h,0,h]; n["matrix"][4:]=[x,y]
            n["color"]=nums(p.get("color","Color(1,1,1,1)"))
            # Polygon masks are rasterized in local space, with the exact source color.
            xy=list(zip(n["polygon"][::2],n["polygon"][1::2]))
            if xy:
                import math
                l=math.floor(min(x for x,y in xy)); t=math.floor(min(y for x,y in xy)); r=math.ceil(max(x for x,y in xy)); b=math.ceil(max(y for x,y in xy))
                if r>l and b>t:
                    im=Image.new("RGBA",(r-l,b-t))
                    ImageDraw.Draw(im).polygon([(x-l,y-t) for x,y in xy],fill=tuple(round(max(0,min(1,c))*255) for c in n["color"]))
                    key="polygons/"+rel.replace("/","_").replace(".","_")+"_"+name.replace("/","_")
                    dest=OUT/(key+".png"); dest.parent.mkdir(parents=True,exist_ok=True); im.save(dest)
                    n.update(tex=key,offset=[l,t],centered=False)
                    n.pop("color",None)
        if "text" in p:
            key=rel.replace("/","_").replace(".","_")+"_"+name.replace("/","_")
            n.update(render_text(p,ext,key)); n["centered"]=False
            if typ=="Label": n["matrix"][4:]=[float(p.get("offset_left","0")),float(p.get("offset_top","0"))]
        if typ not in ("Node2D","Sprite2D","AnimatedSprite2D","Polygon2D","ColorRect","Label"):
            warnings.add(typ)
        out.append(n)
    return out

# Include instance IDs, which Godot encodes as expressions in the node header.
old_sections=sections
def sections(p):
    sec=old_sections(p)
    headers=list(re.finditer(r"(?m)^\[(\w+)([^\n]*)\]\s*$",p.read_text(encoding="utf-8-sig")))
    for (k,a,pr),h in zip(sec,headers):
        if k=="node":
            m=re.search(r'instance=ExtResource\("([^"]+)"\)',h[2])
            if m: a["_instance"]=m[1]
    return sec

def expanded(rel,prefix="",override=None,stack=()):
    if rel in stack: raise ValueError(f"Cyclic scene {rel}")
    sec=sections(ROOT/rel)
    ext={a["id"]:path(a["path"]) for k,a,p in sec if k=="ext_resource"}
    nodes=graph(rel,prefix,override,stack)
    byname={n["name"]:n for n in nodes}
    result=[]
    for k,a,p in sec:
        if k!="node": continue
        root="parent" not in a
        if root and override is None: continue
        parent=prefix if root else (prefix if a["parent"]=="." else "/".join(filter(None,[prefix,a["parent"]])))
        name=override[0] if root else "/".join(filter(None,[parent,a["name"]]))
        if "_instance" in a:
            result+=expanded(ext[a["_instance"]],name,(name,p,ext),stack+(rel,))
        else: result.append(byname[name])
    return result

flow=json.loads((ROOT/"data/flow.json").read_text(encoding="utf-8"))
scene_paths={path(v["scene"]) for v in flow.values()}
scenes={p:expanded(p) for p in sorted(scene_paths)}
for id,f in flow.items():
    if not scenes[path(f["scene"])]: raise ValueError(f"Empty scene {id}")
    for h in f.get("hits",[]):
        for a in h["a"]:
            if a["type"] in ("NAVIGATE","PHONE","OVERLAY") and not a["to"].startswith("@") and a["to"] not in flow: raise ValueError(f"Missing target {id} -> {a['to']}")
(OUT/"flow.json").write_text(json.dumps(flow,ensure_ascii=False),encoding="utf-8")
(OUT/"scenes.json").write_text(json.dumps(scenes,ensure_ascii=False),encoding="utf-8")
(OUT/"animations.json").write_text(json.dumps(animations),encoding="utf-8")
video=UNITY/"Assets/StreamingAssets/intro.mp4"
video.parent.mkdir(parents=True,exist_ok=True)
subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(),"-y","-i",str(ROOT/"cinematics/nightmare.ogv"),"-c:v","libx264","-pix_fmt","yuv420p","-c:a","aac","-movflags","+faststart",str(video)],check=True)
print(f"Imported {len(flow)} screens / {len(scenes)} unique scenes. Other node types: {sorted(warnings)}")
