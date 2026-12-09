# impl-B 引き継ぎ（/duck）
- 完了・コミット済み（novel-duck）。make test-engine_world 2368 件緑（duck 14 件を TestRemoteDebug へ）。
- 口: App.RemoteDebug.remoteDuck（handleRemote の "POST /duck"）。印は RemoteNext#ducked → DevTools.StateRec#ducked → Hooks#ducked → Runner.playAudio → Output.applyAudio（duckedMixer）。
- answerRemote は JVM のメソッド上限に当たったので handled へ切り出した。
