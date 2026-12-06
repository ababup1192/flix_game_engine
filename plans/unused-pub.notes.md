
## App.withDebugView・App.withLoadWaitStyle の削除
- 消した: withDebugView と debugView 欄・DebugViewFn・debugViewOf・Halt の finishPaused/renderPaused/DebugChannels・RemoteDebug の debugView の腕・Annotate.applyInspectPoly（連鎖で参照 0）。withLoadWaitStyle・LoadWaitStyle・loadWaitStyle 欄・Context#styleOf・testFreezeHolds。
- 押した時の待ちの frozen は false 固定（元の KeepRunning と同じ動き）。
- 残り: Annotate.hitsFromDrawables・applyInspect・applyInspectTiles は test だけから使われる（次の整理の候補）。
- 通した: make check・test-engine_world 2243 通過・layers check・apidigest・game-starter(2D/3D) check。
