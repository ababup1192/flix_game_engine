段①: Render は launcher.go の Render→Headless(SceneRender.one)・PNG は Flix 側が debug/<場面>.png。go では最後に案内の場所が無い→Render の後に sheet.go で書く。
段②: go/internal/launcher/sheet.go(WriteSheet)・Render から呼ぶ・テスト緑・cmd_launch の help と tools.md 1 行
段③: build/sheettry で title main walk → sheet.png 1952x416・案内の行が出た・1 場面では出ない
