# unused-pub 引き継ぎ
- 洗い出し: 参照 0 の (a)(b) 77 本を templates・bench・engine_full/src・engine_web/src・go・docs と突き合わせた。src だけの索引は engine_full・bench の web/ を見ないので、70 本は外から使われていて残す。
- 消す 6 本: RemoteDebug.portFromEnv・portOf・portToOpen・startQuiet・defaultParams、WebGpuWindow.shouldClose。withDebugView・withLoadWaitStyle は game 向けの builder なので残す。
