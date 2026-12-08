package tapecheck

import (
	"fmt"
	"image"
	"image/color"
	"image/jpeg"
	"os"
	"os/exec"
	"path/filepath"

	"github.com/ababup1192/flix_game_engine/go/internal/tape"
)

// checkRealFFmpeg は tape の go のテスト（偽の ffmpeg）が見られない、本物の ffmpeg との約束を 2 つ確かめる。
//  1. strip の並びの行・列の向きが cellOrigin と同じ（2 行に重なる長さで、最後のコマに映像が入る）
//  2. 縮める旗（ShrinkVideoArgs）が通る
func checkRealFFmpeg(f *fixtures) error {
	long, err := f.video(90, "108x192")
	if err != nil {
		return err
	}
	ff, err := findFFmpeg()
	if err != nil {
		return err
	}
	strip := filepath.Join(f.work, "long-strip.jpg")
	st, err := tape.MakeStrip(ff, long, strip, 90)
	if err != nil {
		return err
	}
	if st.Rows < 2 {
		return fmt.Errorf("90 秒の strip が %d 行（2 行以上のはず）", st.Rows)
	}
	img, err := readJPEG(strip)
	if err != nil {
		return err
	}
	last := st.Count - 1
	x, y := (last%st.Cols)*st.W, (last/st.Cols)*st.H
	if l := meanLuma(img, image.Rect(x, y, x+st.W, y+st.H)); l < 8 {
		return fmt.Errorf("最後のコマ（%d, %d）が黒い（平均の明るさ %.1f）", x, y, l)
	}
	short, err := f.video(2, "270x480")
	if err != nil {
		return err
	}
	dst := filepath.Join(f.work, "shrunk.mp4")
	args := append([]string{"-hide_banner", "-loglevel", "error", "-y", "-i", short}, tape.ShrinkVideoArgs...)
	if out, err := exec.Command(ff, append(args, dst)...).CombinedOutput(); err != nil {
		return fmt.Errorf("縮める旗が通らない: %v\n%s", err, out)
	}
	if info, err := os.Stat(dst); err != nil || info.Size() == 0 {
		return fmt.Errorf("縮めた動画が空: %v", err)
	}
	return nil
}

func readJPEG(path string) (image.Image, error) {
	r, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer r.Close()
	return jpeg.Decode(r)
}

// meanLuma は r の中の画素の明るさ（0〜255）の平均。
func meanLuma(img image.Image, r image.Rectangle) float64 {
	var sum float64
	for y := r.Min.Y; y < r.Max.Y; y++ {
		for x := r.Min.X; x < r.Max.X; x++ {
			sum += float64(color.GrayModel.Convert(img.At(x, y)).(color.Gray).Y)
		}
	}
	return sum / float64((r.Dx())*(r.Dy()))
}
