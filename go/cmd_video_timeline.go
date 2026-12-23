package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/capturesize"
	"github.com/ababup1192/flix_game_engine/go/internal/ffmpegcmd"
	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
	"github.com/ababup1192/flix_game_engine/go/internal/proctree"
	"github.com/ababup1192/flix_game_engine/go/internal/timelinevideo"
)

// isTimelineVideo は引数が flow でなく、project.json の videos の映像を指すか。
func isTimelineVideo(args []string) bool {
	name := timelinevideo.Positional(args)
	if name == "" || strings.HasSuffix(name, ".flow") {
		return false
	}
	// WhyNot: .flow の付かない台本を断らない — 今までの video は名前の形を見ずに受けていた。
	info, err := os.Stat(name)
	return err != nil || info.IsDir()
}

func timelineDeps(l *launcher.Launcher) timelinevideo.Deps {
	return timelinevideo.Deps{
		Root: l.Root, Out: os.Stdout, Err: os.Stderr,
		Prebuild: l.RunPrebuild,
		BuildJar: l.BuildHeadlessJar,
		Worker: func(entry string, vars map[string]string) (*exec.Cmd, error) {
			cmd, err := l.HeadlessCommand(entry)
			if err != nil {
				return nil, err
			}
			cmd.Env = timelinevideo.WorkerEnv(os.Environ(), vars)
			return cmd, nil
		},
		FFmpeg: func() (string, error) {
			p, _, err := ffmpegcmd.Resolve(l.Root, l.Engine)
			return p, err
		},
	}
}

func runTimelineVideo(args []string) int {
	o, err := timelinevideo.Parse(args)
	if err != nil {
		fmt.Fprintf(os.Stderr, "video: %v\n%s\n", err, timelinevideo.Usage)
		return 2
	}
	root, err := os.Getwd()
	if err != nil {
		fmt.Fprintln(os.Stderr, "video:", err)
		return 2
	}
	l, err := launcher.New(root)
	if err != nil {
		fmt.Fprintln(os.Stderr, "video:", err)
		return 2
	}
	ctx, stop := proctree.Interrupted()
	defer stop()
	return timelinevideo.Run(ctx, o, timelineDeps(l))
}

// splitAt は render の --at と --video を取り出す。
func splitAt(args []string) (times []float64, name string, rest []string, ok bool, err error) {
	for i := 0; i < len(args); i++ {
		flag, value, inline := strings.Cut(args[i], "=")
		if flag != "--at" && flag != "--video" {
			rest = append(rest, args[i])
			continue
		}
		if !inline {
			if i+1 >= len(args) {
				return nil, "", nil, false, fmt.Errorf("%s の値が無い", flag)
			}
			i++
			value = args[i]
		}
		if flag == "--video" {
			name = value
			continue
		}
		ok = true
		for _, f := range strings.FieldsFunc(value, func(r rune) bool { return r == ',' || r == ' ' }) {
			t, err := strconv.ParseFloat(f, 64)
			if err != nil || !(t >= 0) || t > 1e6 {
				return nil, "", nil, false, fmt.Errorf("--at の %q は秒数でない（例 --at 4.5,9.2）", f)
			}
			times = append(times, t)
		}
	}
	if ok && len(times) == 0 {
		return nil, "", nil, false, errors.New("--at に時刻が無い（例 --at 4.5,9.2）")
	}
	if name != "" && !ok {
		return nil, "", nil, false, errors.New("--video は --at と一緒に使う")
	}
	return times, name, rest, ok, nil
}

func renderAt(l *launcher.Launcher, name string, times []float64, size capturesize.Size, vars map[string]string) int {
	if name == "" {
		p, err := timelinevideo.LoadProject(l.Root)
		if err != nil {
			fmt.Fprintln(l.Stderr, "render:", err)
			return 2
		}
		names := p.Names()
		if len(names) != 1 {
			fmt.Fprintf(l.Stderr, "render: --at は project.json の videos の映像を描く。--video <名前> で選ぶ（今は %d 本）\n%s", len(names), p.List())
			return 2
		}
		name = names[0]
	}
	want := ""
	if size.Width > 0 {
		want = fmt.Sprintf("%dx%d", size.Width, size.Height)
	}
	ctx, stop := proctree.Interrupted()
	defer stop()
	shots, err := timelinevideo.Stills(ctx, name, times, want, vars, timelineDeps(l))
	if err != nil {
		fmt.Fprintln(l.Stderr, "render:", err)
		return 1
	}
	if path, names, err := launcher.WriteSheet(l.Root, shots); err != nil {
		fmt.Fprintf(l.Stderr, "[fge] 並べた 1 枚を書けません: %v\n", err)
	} else if path != "" {
		fmt.Fprintln(l.Stderr, launcher.SheetNote(path, names))
	}
	return 0
}
