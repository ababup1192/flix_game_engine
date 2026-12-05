package cdptest

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

const (
	// EnvMode は偽の Chrome の動き。設定されていて、かつ引数に --remote-debugging-port=0 がある時だけ子は偽になる。
	EnvMode = "FGE_FAKE_CHROME_MODE"
	// EnvPort は子がつなぐ偽サーバの番地。
	EnvPort = "FGE_FAKE_CHROME_PORT"
)

// Mode は偽の Chrome の動き 5 つ。
type Mode string

const (
	ModeNormal   Mode = "normal"   // 口を書いて、偽サーバにつないだまま待つ。Browser.close で終わる
	ModeExit     Mode = "exit"     // 何か書いてすぐ終わる
	ModeNoPort   Mode = "noport"   // 口を書かない
	ModeNoPage   Mode = "nopage"   // 口は書くが /json/list に頁が出ない
	ModeStubborn Mode = "stubborn" // Browser.close を受けても止まらない（SIGKILL まで居る）
)

// maxLife は偽の子の寿命の上限。親が SIGKILL された時・後始末が流れなかった時に孤児を残さない。
const maxLife = 30 * time.Second

// RunFakeChromeIfAsked は TestMain の先頭で呼ぶ。偽の Chrome として起こされたなら、動いて os.Exit する。
//
// WhyNot: flag.Parse（m.Run の中）より前に呼ぶ。偽の Chrome に渡る --headless=new などの旗で testing が落ちる。
// 合図を環境変数と引数の両方にするのは、外から環境変数が漏れても親のテストが偽にならないため。
func RunFakeChromeIfAsked() {
	mode := os.Getenv(EnvMode)
	if mode == "" {
		return
	}
	asked := false
	dir := ""
	for _, a := range os.Args[1:] {
		if a == "--remote-debugging-port=0" {
			asked = true
		}
		if v, ok := strings.CutPrefix(a, "--user-data-dir="); ok {
			dir = v
		}
	}
	if !asked {
		return
	}
	time.AfterFunc(maxLife, func() { os.Exit(2) })
	os.Exit(runFakeChrome(Mode(mode), dir))
}

func runFakeChrome(mode Mode, dir string) int {
	switch mode {
	case ModeExit:
		fmt.Fprintln(os.Stderr, "fake chrome: refusing to start")
		return 3
	case ModeNoPort:
		select {}
	}
	port := os.Getenv(EnvPort)
	hold, err := openHold(port)
	if err != nil {
		fmt.Fprintln(os.Stderr, "fake chrome:", err)
		return 4
	}
	if err := writePortFile(dir, port); err != nil {
		fmt.Fprintln(os.Stderr, "fake chrome:", err)
		return 4
	}
	_, _ = io.Copy(io.Discard, hold)
	if mode == ModeStubborn {
		select {}
	}
	return 0
}

// openHold は偽サーバの /_fake/hold へ TCP でつなぎ、応答の頭が返るまで読む。引数もここで名乗る。
func openHold(port string) (net.Conn, error) {
	conn, err := net.DialTimeout("tcp", "127.0.0.1:"+port, 5*time.Second)
	if err != nil {
		return nil, err
	}
	args, _ := json.Marshal(os.Args[1:])
	req := "GET /_fake/hold?args=" + url.QueryEscape(string(args)) + " HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n"
	if _, err := io.WriteString(conn, req); err != nil {
		return nil, err
	}
	// 頭の読み切りまでが偽サーバの記録の済んだ合図。口を書く前に済ませる。
	r := bufio.NewReader(conn)
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			return nil, err
		}
		if line == "\r\n" {
			return &bufferedConn{Conn: conn, r: r}, nil
		}
	}
}

type bufferedConn struct {
	net.Conn
	r *bufio.Reader
}

func (b *bufferedConn) Read(p []byte) (int, error) { return b.r.Read(p) }

// writePortFile は DevToolsActivePort を一度に現れる形で書く（読む側が半端な行を見ない）。
func writePortFile(dir, port string) error {
	if _, err := strconv.Atoi(port); err != nil || dir == "" {
		return fmt.Errorf("port %q・user-data-dir %q が使えない", port, dir)
	}
	tmp := filepath.Join(dir, "DevToolsActivePort.tmp")
	if err := os.WriteFile(tmp, []byte(port+"\n"+BrowserPath+"\n"), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, filepath.Join(dir, "DevToolsActivePort"))
}

// UseFakeChrome は FGE_CHROME をテストバイナリ自身へ向け、偽の Chrome を srv につなぐ。t.Setenv なので t.Parallel とは併用できない。
// 返す値は偽の実行ファイルの道。
func UseFakeChrome(t testing.TB, srv *Server, mode Mode) string {
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	if mode == ModeNoPage {
		srv.hidePage()
	}
	t.Setenv("FGE_CHROME", exe)
	t.Setenv(EnvMode, string(mode))
	t.Setenv(EnvPort, strconv.Itoa(srv.Port()))
	return exe
}
