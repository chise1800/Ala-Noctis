using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEditor.Build.Reporting;
using UnityEngine;
using System.IO;

public sealed class AlaImportSettings : AssetPostprocessor
{
    void OnPreprocessTexture()
    {
        if (!assetPath.StartsWith("Assets/Resources/Ala/")) return;
        var t=(TextureImporter)assetImporter;
        t.textureType=TextureImporterType.Default;
        t.maxTextureSize=8192;
        t.textureCompression=TextureImporterCompression.Uncompressed;
        t.mipmapEnabled=false;
        t.alphaIsTransparency=true;
        t.npotScale=TextureImporterNPOTScale.None;
        t.wrapMode=TextureWrapMode.Clamp;
        t.filterMode=FilterMode.Bilinear;
        if(assetPath.EndsWith("/inspect_cursor.png.png")) { t.isReadable=true; t.alphaIsTransparency=true; }
    }
}
[InitializeOnLoad]
public static class AlaProject
{
    const string ScenePath="Assets/Scenes/AlaNoctis.unity";
    static AlaProject(){ EditorApplication.delayCall += EnsureScene; }
    static void EnsureScene()
    {
        if (EditorApplication.isPlayingOrWillChangePlaymode || File.Exists(ScenePath)) return;
        if (!File.Exists("Assets/Resources/Ala/flow.json")) return;
        CreateScene();
    }
    [MenuItem("Ala Noctis/Create launch scene")]
    public static void CreateScene()
    {
        Directory.CreateDirectory("Assets/Scenes");
        var scene=EditorSceneManager.NewScene(NewSceneSetup.EmptyScene,NewSceneMode.Single);
        var camera=new GameObject("Main Camera");
        camera.tag="MainCamera";
        var cam=camera.AddComponent<Camera>();
        cam.clearFlags=CameraClearFlags.SolidColor;
        cam.backgroundColor=Color.black;
        camera.AddComponent<AudioListener>();
        var go=new GameObject("Ala Noctis");
        go.AddComponent<AlaRuntime>();
        EditorSceneManager.SaveScene(scene,ScenePath);
        EditorBuildSettings.scenes=new[]{new EditorBuildSettingsScene(ScenePath,true)};
        PlayerSettings.productName="Ala Noctis";
        PlayerSettings.companyName="Ala Noctis";
        PlayerSettings.defaultScreenWidth=1920;
        PlayerSettings.defaultScreenHeight=1080;
        PlayerSettings.fullScreenMode=FullScreenMode.FullScreenWindow;
        PlayerSettings.runInBackground=false;
        PlayerSettings.SetUseDefaultGraphicsAPIs(BuildTarget.StandaloneWindows64,false);
        PlayerSettings.SetGraphicsAPIs(BuildTarget.StandaloneWindows64,new[]{UnityEngine.Rendering.GraphicsDeviceType.Direct3D11});
        AssetDatabase.SaveAssets();
    }
    public static void CloudPreExport()
    {
        if(!File.Exists("Assets/Resources/Ala/flow.json") || !File.Exists("Assets/StreamingAssets/intro.mp4")) throw new System.Exception("Ala asset conversion missing. Configure cloud-prebuild.sh.");
        if(!File.Exists(ScenePath)) throw new System.Exception("Launch scene missing.");
        EditorBuildSettings.scenes=new[]{new EditorBuildSettingsScene(ScenePath,true)};
        PlayerSettings.productName="Ala Noctis";
        PlayerSettings.companyName="Ala Noctis";
        PlayerSettings.defaultScreenWidth=1920;
        PlayerSettings.defaultScreenHeight=1080;
        PlayerSettings.fullScreenMode=FullScreenMode.FullScreenWindow;
        PlayerSettings.runInBackground=false;
        PlayerSettings.SetUseDefaultGraphicsAPIs(BuildTarget.StandaloneWindows64,false);
        PlayerSettings.SetGraphicsAPIs(BuildTarget.StandaloneWindows64,new[]{UnityEngine.Rendering.GraphicsDeviceType.Direct3D11});
        AssetDatabase.SaveAssets();
    }
    [MenuItem("Ala Noctis/Build Windows x64")]
    public static void BuildWindows()
    {
        if(!File.Exists("Assets/Resources/Ala/flow.json")) throw new System.Exception("Run Tools/import_godot.py first.");
        if(Application.isBatchMode || !File.Exists(ScenePath)) CreateScene();
        Directory.CreateDirectory("Builds/Windows");
        var report=BuildPipeline.BuildPlayer(new[]{ScenePath},"Builds/Windows/Ala-Noctis.exe",BuildTarget.StandaloneWindows64,BuildOptions.None);
        if(report.summary.result!=BuildResult.Succeeded) throw new System.Exception("Windows build: "+report.summary.result);
    }
}
