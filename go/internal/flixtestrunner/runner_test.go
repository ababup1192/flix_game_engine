package flixtestrunner

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"sync"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/shellrun"
)

// sampleTests は、通る・期待と違う・例外・標準エラー・子のスレッドの標準エラー・Skip・同じファイルを取り合う、の 1 件ずつ。
const sampleTests = `mod TestSample {
    import java.io.{File, FileWriter}
    import java.lang.{IllegalStateException, System, Thread}
    import java.nio.file.Files

    @Test
    def testAssertFails(): Unit \ Assert = Assert.assertEq(expected = 2, Sample.one())

    @Test
    def testChildThreadWritesErr(): Unit \ {Assert, IO} =
        region rc { spawn System.err.println("child") @ rc };
        Assert.assertEq(expected = 1, Sample.one())

    @Test
    def testPasses(): Unit \ Assert = Assert.assertEq(expected = 1, Sample.one())

    @Test
    def testSharedFileA(): Unit \ {Assert, IO} = Assert.assertEq(expected = "a", writeAndRead("a", 0i64))

    @Test
    def testSharedFileB(): Unit \ {Assert, IO} = Assert.assertEq(expected = "b", writeAndRead("b", 300i64))

    @Test
    @Skip
    def testSkipped(): Unit \ Assert = Assert.assertEq(expected = 2, Sample.one())

    @Test
    def testThrows(): Unit \ IO = throw new IllegalStateException("boom")

    @Test
    def testWritesErr(): Unit \ {Assert, IO} = { System.err.println("err"); Assert.assertEq(expected = 1, Sample.one()) }

    def writeAndRead(text: String, delay: Int64): String \ IO =
        let file = new File("shared.txt");
        Thread.sleep(delay);
        let writer = new FileWriter(file);
        writer.write(text);
        writer.close();
        Thread.sleep(1000i64);
        Files.readString(file.toPath())
}
`

var (
	ansi       = regexp.MustCompile("\x1b\\[[0-9;]*m")
	resultLine = regexp.MustCompile(`(PASS|FAIL|SKIP)\s+(TestSample\.\w+)`)
	countLine  = regexp.MustCompile(`Passed: \d+, Failed: \d+\. Skipped: \d+`)
)

func isFile(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.Mode().IsRegular()
}

func flixTest(t *testing.T, jobs string) (code int, output string) {
	t.Helper()
	engine, err := filepath.Abs(filepath.Join("..", "..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	manifest, err := os.ReadFile(filepath.Join(engine, "engine_full", "flix.toml"))
	if err != nil {
		t.Fatal(err)
	}
	version := regexp.MustCompile(`(?m)^flix\s*=.*$`).Find(manifest)
	dir := t.TempDir()
	for path, body := range map[string]string{
		"flix.toml":            "[package]\nversion = \"0.1.0\"\n" + string(version) + "\n",
		"src/Sample.flix":      "pub mod Sample { pub def one(): Int32 = 1 }\n",
		"test/TestSample.flix": sampleTests,
	} {
		full := filepath.Join(dir, path)
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	cmd, err := shellrun.Command(filepath.Join(engine, "bin", "flix"), "test")
	if err != nil {
		t.Fatal(err)
	}
	cmd.Dir = dir
	cmd.Env = append(os.Environ(), "FGE_TEST_JOBS="+jobs, "FGE_MAX_RAM_PERCENT=60")
	// WhyNot: 標準エラーと一緒に読まない — 1 件ずつの時は、テストが書いた標準エラーが結果の行の途中に割り込む。
	out, err := cmd.Output()
	if _, exited := err.(*exec.ExitError); err != nil && !exited {
		t.Fatal(err)
	}
	return cmd.ProcessState.ExitCode(), ansi.ReplaceAllString(string(out), "")
}

// 同時に流しても、1 件ずつの時と同じ並びで同じ合否と件数になる。
func TestParallelReportsTheSameResults(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("Windows は 1 件ずつ流す")
	}
	find, err := shellrun.Command(filepath.Join("..", "..", "..", "bin", "flix"))
	if err != nil {
		t.Fatal(err)
	}
	find.Env = append(os.Environ(), "FLIX_PRINT_JAR=1")
	if jar, err := find.Output(); err != nil || !isFile(strings.TrimSpace(string(jar))) {
		t.Skip("flix.jar が無い")
	}
	var serial, parallel string
	var serialCode, parallelCode int
	var wg sync.WaitGroup
	wg.Add(2)
	go func() { defer wg.Done(); serialCode, serial = flixTest(t, "1") }()
	go func() { defer wg.Done(); parallelCode, parallel = flixTest(t, "4") }()
	wg.Wait()
	summary := func(out string) string {
		var lines []string
		for _, m := range resultLine.FindAllStringSubmatch(out, -1) {
			lines = append(lines, m[1]+" "+m[2])
		}
		return strings.Join(append(lines, countLine.FindString(out)), "\n")
	}
	if !strings.Contains(serial, "Passed: 3, Failed: 4. Skipped: 1") {
		t.Fatalf("1 件ずつの結果が見本と違う:\n%s", serial)
	}
	if got, want := summary(parallel), summary(serial); got != want || parallelCode != serialCode {
		t.Errorf("同時に流した結果が違う（終了コード %d・%d）\n--- 同時\n%s\n--- 1 件ずつ\n%s", parallelCode, serialCode, got, want)
	}
	if !strings.Contains(parallel, "TestSample.testSharedFileA（java.lang.AssertionError") {
		t.Errorf("同じファイルを取り合ったテストの知らせが無い:\n%s", parallel)
	}
}
