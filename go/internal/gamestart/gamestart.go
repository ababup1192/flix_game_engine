// Package gamestart は、作った後に手を入れた新しいゲームか（作った時に書いた決まりを求める相手か）を見分ける。
package gamestart

import (
	"os"
	"path/filepath"

	"github.com/ababup1192/flix_game_engine/go/internal/visualfloor"
)

// Changed は、作った時の指紋 initial があるゲームで、その後に中身が変わったか。
// initial が空（その決まりができる前の版で作ったゲーム）と、engine のリポの中（templates・bench）は false。
func Changed(root, initial string) (bool, error) {
	if initial == "" || InsideEngine(root) {
		return false, nil
	}
	stamp, err := visualfloor.Stamp(root)
	return err == nil && stamp != initial, err
}

// InsideEngine は root が engine のリポの中（templates・bench）か。
func InsideEngine(root string) bool {
	abs, err := filepath.Abs(root)
	if err != nil {
		return false
	}
	for dir := filepath.Dir(abs); ; dir = filepath.Dir(dir) {
		if _, err := os.Stat(filepath.Join(dir, "agents-pack", "AGENTS.core.md")); err == nil {
			_, err := os.Stat(filepath.Join(dir, "go", "go.mod"))
			return err == nil
		}
		if dir == filepath.Dir(dir) {
			return false
		}
	}
}
