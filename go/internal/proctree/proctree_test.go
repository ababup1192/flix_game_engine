//go:build !windows

package proctree

import (
	"bufio"
	"os"
	"os/exec"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// 子と孫は、このテストの実行ファイル自身。
func TestHelper(t *testing.T) {
	switch os.Getenv("PROCTREE_HELPER") {
	case "parent":
		child := exec.Command(os.Args[0], "-test.run=^TestHelper$")
		child.Env = append(os.Environ(), "PROCTREE_HELPER=child")
		out, _ := child.StdoutPipe()
		if err := child.Start(); err != nil {
			t.Fatal(err)
		}
		_, _ = bufio.NewReader(out).ReadString('\n')
		os.Stdout.WriteString(strconv.Itoa(child.Process.Pid) + "\n")
		time.Sleep(time.Minute)
	case "child":
		signal.Ignore(syscall.SIGTERM)
		os.Stdout.WriteString("ready\n")
		time.Sleep(time.Minute)
	default:
		t.Skip("ほかのテストからだけ起こす")
	}
}

func startFamily(t *testing.T) (*Tree, int) {
	t.Helper()
	cmd := exec.Command(os.Args[0], "-test.run=^TestHelper$")
	cmd.Env = append(os.Environ(), "PROCTREE_HELPER=parent")
	out, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	tree, err := Start(cmd)
	if err != nil {
		t.Fatal(err)
	}
	line, err := bufio.NewReader(out).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	grandchild, err := strconv.Atoi(strings.TrimSpace(line))
	if err != nil {
		t.Fatal(err)
	}
	return tree, grandchild
}

func waitGone(t *testing.T, pid int) {
	t.Helper()
	for i := 0; i < 100; i++ {
		if syscall.Kill(pid, 0) != nil {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("孫 %d が残っている", pid)
}

func TestKillStopsGrandchildren(t *testing.T) {
	tree, grandchild := startFamily(t)
	tree.Kill()
	_ = tree.Wait()
	waitGone(t, grandchild)
}

// 先頭は頼むとすぐ終わり、孫は頼みを聞かない。
func TestStopAlsoEndsGrandchildrenThatIgnoreTheRequest(t *testing.T) {
	stopGrace = 300 * time.Millisecond
	tree, grandchild := startFamily(t)
	go tree.Stop()
	time.Sleep(50 * time.Millisecond)
	_ = tree.Wait()
	waitGone(t, grandchild)
}
