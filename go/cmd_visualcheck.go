package main

import (
	"bytes"
	"fmt"
	"image"
	"image/png"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/ababup1192/flix_game_engine/go/internal/ffmpegcmd"
	"github.com/ababup1192/flix_game_engine/go/internal/launcher"
	"github.com/ababup1192/flix_game_engine/go/internal/visualfloor"
)

func init() {
	register("visual-check", "プレイ画面と主要操作の変化を検証。visual-check <role|x,y> [--hold] [--cpu]", cmdVisualCheck)
}
func cmdVisualCheck(out, errOut *strings.Builder, args []string, _ bool) int {
	args, hold := dropFlag(args, "--hold")
	args, cpu := dropFlag(args, "--cpu")
	if len(args) != 1 || !regexp.MustCompile(`^([a-zA-Z0-9_-]+|[0-9]+,[0-9]+)$`).MatchString(args[0]) {
		fmt.Fprintln(errOut, "bin/fge visual-check <e2e/vocab.json の主要操作role または x,y> [--hold] [--cpu]")
		return 2
	}
	root, e := os.Getwd()
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	l, e := launcher.New(root)
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	vars := map[string]string{}
	if cpu {
		vars["FGE_GPU"] = "off"
	}
	stamp, e := visualfloor.Stamp(root)
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	if code := l.RenderAll(vars); code != 0 {
		return code
	}
	f, e := os.Open(filepath.Join(root, "build/shots/main.png"))
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	img, e := png.Decode(f)
	f.Close()
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	stats, e := visualfloor.Still(img)
	fmt.Fprintln(out, stats)
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	ff, _, e := ffmpegcmd.Resolve(root, l.Engine)
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	dir := "debug/visual-check"
	if e = os.MkdirAll(dir, 0755); e != nil {
		return orAbort(errOut, 0, e)
	}
	self, e := os.Executable()
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	action := "tap " + args[0]
	if hold {
		action = "hold " + args[0] + " 20f"
	}
	var clips [2][]image.Image
	for i, op := range []string{"wait 1f", action} {
		name := []string{"idle", "action"}[i]
		path := dir + "/" + name + ".mp4"
		flow, e := os.CreateTemp(dir, "visual-*.flow")
		if e != nil {
			return orAbort(errOut, 0, e)
		}
		defer os.Remove(flow.Name())
		rest := 59
		if hold && i == 1 {
			rest = 40
		}
		_, e = fmt.Fprintf(flow, "fps 60\nstart shot:main\nwait 6f\nmark in_play\n%s\nwait %df\nmark out_play\n", op, rest)
		closeErr := flow.Close()
		if e != nil {
			return orAbort(errOut, 0, e)
		}
		if closeErr != nil {
			return orAbort(errOut, 0, closeErr)
		}
		opts := []string{"video", flow.Name(), "--out", path, "--fps", "30"}
		if cpu {
			opts = append(opts, "--cpu")
		}
		c := exec.Command(self, opts...)
		c.Stderr = os.Stderr
		c.Stdout = os.Stderr
		if e = c.Run(); e != nil {
			return orAbort(errOut, 0, e)
		}
		clips[i], e = decodeVisual(ff, path)
		if e != nil {
			return orAbort(errOut, 0, e)
		}
	}
	changes, e := visualfloor.Motion(clips[0], clips[1])
	fmt.Fprintf(out, "操作差分 %d フレーム（%s）\n", changes, dir)
	if e != nil {
		return orAbort(errOut, 0, e)
	}
	return orAbort(errOut, 0, visualfloor.Save(root, stamp, action, stats, changes))
}
func decodeVisual(ff, path string) ([]image.Image, error) {
	cmd := exec.Command(ff, "-v", "error", "-i", path, "-vf", "scale=320:180", "-frames:v", "31", "-f", "rawvideo", "-pix_fmt", "rgba", "-")
	var data bytes.Buffer
	cmd.Stdout = &data
	cmd.Stderr = os.Stderr
	if e := cmd.Run(); e != nil {
		return nil, e
	}
	const size = 320 * 180 * 4
	if data.Len() != 30*size {
		return nil, fmt.Errorf("%s: 30フレームの映像が必要です", path)
	}
	var frames []image.Image
	for data.Len() > 0 {
		frames = append(frames, &image.RGBA{Pix: data.Next(size), Stride: 320 * 4, Rect: image.Rect(0, 0, 320, 180)})
	}
	return frames, nil
}
