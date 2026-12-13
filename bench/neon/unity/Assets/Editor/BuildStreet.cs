using UnityEditor;
using UnityEditor.Build;
using UnityEditor.Build.Reporting;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using System.IO;
using System;

public static class BuildStreet
{
    public static void Run() {
        PlayerSettings.companyName = "LocalBench";
        PlayerSettings.productName = "Kirisame";
        PlayerSettings.SplashScreen.show = false;
        PlayerSettings.SetApplicationIdentifier(NamedBuildTarget.Standalone,"local.fge.kirisame");
        PlayerSettings.defaultScreenWidth = 1920;
        PlayerSettings.defaultScreenHeight = 1080;
        PlayerSettings.fullScreenMode = FullScreenMode.Windowed;
        PlayerSettings.resizableWindow = false;
        PlayerSettings.macRetinaSupport = true;
        PlayerSettings.runInBackground = true;
        PlayerSettings.colorSpace = ColorSpace.Linear;
        PlayerSettings.SetScriptingBackend(NamedBuildTarget.Standalone,ScriptingImplementation.Mono2x);
        PlayerSettings.SetUseDefaultGraphicsAPIs(BuildTarget.StandaloneOSX,false);
        PlayerSettings.SetGraphicsAPIs(BuildTarget.StandaloneOSX,new[]{GraphicsDeviceType.Metal});
        var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
        new GameObject("Kirisame").AddComponent<Street>();
        string path = "Assets/Street.unity";
        EditorSceneManager.SaveScene(scene,path);
        Directory.CreateDirectory("Out");
        var report = BuildPipeline.BuildPlayer(new[]{path},"Out/Kirisame.app",BuildTarget.StandaloneOSX,BuildOptions.None);
        if(report.summary.result!=BuildResult.Succeeded) throw new Exception(report.summary.result.ToString());
    }
}
