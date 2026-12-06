# unused-pub 引き継ぎ
- 洗い出し: 参照 0 の (a)(b) 77 本を templates・bench・engine_full/src・engine_web/src・go・docs と突き合わせた。src だけの索引は engine_full・bench の web/ を見ないので、70 本は外から使われていて残す。
- 消す 6 本: RemoteDebug.portFromEnv・portOf・portToOpen・startQuiet・defaultParams、WebGpuWindow.shouldClose。withDebugView・withLoadWaitStyle は game 向けの builder なので残す。

## App.withDebugView・App.withLoadWaitStyle の削除
- 消した: withDebugView と debugView 欄・DebugViewFn・debugViewOf・Halt の finishPaused/renderPaused/DebugChannels・RemoteDebug の debugView の腕・Annotate.applyInspectPoly（連鎖で参照 0）。withLoadWaitStyle・LoadWaitStyle・loadWaitStyle 欄・Context#styleOf・testFreezeHolds。
- 押した時の待ちの frozen は false 固定（元の KeepRunning と同じ動き）。
- 残り: Annotate.hitsFromDrawables・applyInspect・applyInspectTiles は test だけから使われる（次の整理の候補）。
- 通した: make check・test-engine_world 2243 通過・layers check・apidigest・game-starter(2D/3D) check。
