package visualfloor

import (
	"image"
	"image/color"
	"image/draw"
	"testing"
)

func TestMotion(t *testing.T) {
	mk := func(effect string) []image.Image {
		frames := make([]image.Image, 12)
		for f := range frames {
			im := image.NewRGBA(image.Rect(0, 0, 320, 180))
			for y := range 180 {
				for x := range 320 {
					// An animated background with large common changes.
					v := uint8(20 + ((x+3*f)/10)%2*60)
					if effect == "noise" {
						v += uint8((f + x*y) % 14)
					}
					im.SetRGBA(x, y, color.RGBA{v, v, v, 255})
				}
			}
			fill := func(r image.Rectangle, v uint8) {
				draw.Draw(im, r, image.NewUniform(color.RGBA{v, v, v, 255}), image.Point{}, draw.Src)
			}
			switch effect {
			case "move":
				fill(image.Rect(40+f, 70, 54+f, 84), 240)
			case "local":
				fill(image.Rect(40, 70, 54, 84), uint8(120+(f%4)*35))
			case "switch":
				if f >= 4 {
					fill(image.Rect(20, 20, 140, 140), 230)
				}
			case "flash":
				if f%2 == 1 {
					fill(im.Bounds(), 255)
				}
			case "blink":
				if f == 5 {
					fill(image.Rect(20, 20, 140, 140), 230)
				}
			}
			frames[f] = im
		}
		return frames
	}
	idle := mk("idle")
	for _, name := range []string{"move", "local", "switch", "flash", "blink", "noise", "idle"} {
		t.Run(name, func(t *testing.T) {
			action := mk(name)
			count, err := Motion(idle, action)
			pass := name == "move" || name == "local"
			if (err == nil) != pass || (pass && count < 3) {
				t.Fatalf("count=%d, err=%v", count, err)
			}
		})
	}
	if _, e := Motion(idle, nil); e == nil {
		t.Fatal("missing action accepted")
	}
	if _, e := Motion(idle, idle[1:]); e == nil {
		t.Fatal("length mismatch accepted")
	}
	bad := mk("move")
	bad[3] = image.NewRGBA(image.Rect(0, 0, 12, 12))
	if _, e := Motion(idle, bad); e == nil {
		t.Fatal("size mismatch accepted")
	}
}
