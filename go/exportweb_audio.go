package main

import (
	"fmt"
	"github.com/ababup1192/flix_game_engine/go/internal/snd"
	"io"
	"os"
	"path"
	"path/filepath"
	"strings"
)

const audioMagic = "FGEAUD01"

type webAudioRange struct {
	Path     string         `json:"path"`
	Offset   int64          `json:"offset"`
	Length   int64          `json:"length"`
	Fallback *webAudioRange `json:"fallback,omitempty"`
}

func (r webAudioRange) size() int64 {
	if r.Offset == 8 {
		return r.Length + 8
	}
	return r.Length
}
func licensedAudio(rel string) bool {
	return strings.HasPrefix(strings.ToLower(path.Clean(strings.ReplaceAll(rel, "\\", "/"))), "build/licensed-audio/")
}
func hasLicensedAudio(ss []webSound) bool {
	for _, s := range ss {
		if licensedAudio(s.Path) {
			return true
		}
	}
	return false
}
func (b *webBundle) assetRoot(out, rel string) string {
	if b.audioStage != "" && licensedAudio(rel) {
		return b.audioStage
	}
	return out
}

func checkPrivateAudio(game string, b *webBundle) error {
	for _, list := range [][]string{b.Images, b.Files} {
		for _, rel := range list {
			if licensedAudio(rel) {
				return fmt.Errorf("外部音源は sounds 専用です: %s", rel)
			}
		}
	}
	for _, s := range b.Sounds {
		if licensedAudio(s.Path) {
			if err := snd.VerifyLicensedSound(game, s.Path); err != nil {
				return err
			}
		}
	}
	root, err := filepath.EvalSymlinks(game)
	if err != nil {
		return err
	}
	for _, rel := range b.copyList() {
		if licensedAudio(rel) {
			continue
		}
		real, err := filepath.EvalSymlinks(filepath.Join(game, rel))
		if os.IsNotExist(err) && rel == "project.json" {
			continue
		}
		if err != nil {
			return err
		}
		target, err := filepath.Rel(root, real)
		if err != nil || target == ".." || strings.HasPrefix(target, ".."+string(filepath.Separator)) || licensedAudio(target) {
			return fmt.Errorf("ゲーム外または外部音源へのリンクです: %s", rel)
		}
	}
	return nil
}

// 加工した WAV と変換途中のファイルは公開先に置かない。
func transcodeAndPackAudio(game, out string, b *webBundle, atlases []string, c webCompress, enc webEncoders, deferred map[string]bool) (webTranscodeReport, error) {
	var report webTranscodeReport
	if !hasLicensedAudio(b.Sounds) {
		return transcodeWebAssets(out, b, atlases, c, enc), nil
	}
	stage, err := os.MkdirTemp("", "fge-audio-*")
	if err != nil {
		return report, err
	}
	defer os.RemoveAll(stage)
	b.audioStage = stage
	defer func() { b.audioStage = "" }()
	for _, rel := range b.copyList() {
		if !licensedAudio(rel) {
			continue
		}
		data, err := snd.ReadLicensedSound(game, rel)
		if err != nil {
			return report, err
		}
		dest := exportAssetPath(stage, rel)
		if err = os.MkdirAll(filepath.Dir(dest), 0700); err != nil {
			return report, err
		}
		if err = os.WriteFile(dest, data, 0600); err != nil {
			return report, err
		}
	}
	report = transcodeWebAssets(out, b, atlases, c, enc)
	if err = os.MkdirAll(filepath.Join(out, "assets"), 0755); err != nil {
		return report, err
	}
	return reportWithPacks(stage, out, b, deferred, report)
}
func reportWithPacks(stage, out string, b *webBundle, deferred map[string]bool, r webTranscodeReport) (webTranscodeReport, error) {
	b.AudioPacks = map[string]webAudioRange{}
	sizes := map[string]int64{}
	n := 0
	for _, s := range b.Sounds {
		rel := s.Path
		if !licensedAudio(rel) || b.AudioPacks[rel].Length != 0 {
			continue
		}
		suffix := ".pack"
		if deferred[rel] {
			n++
			suffix = fmt.Sprintf("-%d.pack", n)
		}
		served := b.served(rel)
		a, err := appendAudio(out, "audio"+suffix, exportAssetPath(stage, served), sizes)
		if err != nil {
			return r, err
		}
		if a.Offset == 8 {
			r.Sounds.After += 8
		}
		if served != rel {
			f, err := appendAudio(out, "audio-fallback"+suffix, exportAssetPath(stage, rel), sizes)
			if err != nil {
				return r, err
			}
			if f.Offset == 8 {
				r.FallbackBytes += 8
			}
			a.Fallback = &f
			delete(b.Transcoded, rel)
		}
		b.AudioPacks[rel] = a
	}
	return r, validateAudioPacks(out, b)
}
func appendAudio(out, name, src string, sizes map[string]int64) (a webAudioRange, err error) {
	in, err := os.Open(src)
	if err != nil {
		return a, err
	}
	defer in.Close()
	flags := os.O_WRONLY | os.O_APPEND
	if sizes[name] == 0 {
		flags |= os.O_CREATE | os.O_EXCL
	}
	f, err := os.OpenFile(exportAssetPath(out, name), flags, 0644)
	if err != nil {
		return a, err
	}
	defer func() {
		if e := f.Close(); err == nil {
			err = e
		}
	}()
	if sizes[name] == 0 {
		if _, err = f.WriteString(audioMagic); err != nil {
			return a, err
		}
		sizes[name] = 8
	}
	a.Path = name
	a.Offset = sizes[name]
	a.Length, err = io.Copy(f, in)
	sizes[name] += a.Length
	return a, err
}
func validateAudioPacks(out string, b *webBundle) error {
	if _, err := os.Lstat(exportAssetPath(out, "build/licensed-audio")); !os.IsNotExist(err) {
		return fmt.Errorf("外部音源の個別ファイルを公開できません")
	}
	seen := map[string]bool{}
	ends := map[string]int64{}
	deferred := map[string]bool{}
	for _, e := range b.Deferred {
		deferred[e.Path] = true
	}
	n := 0
	for _, s := range b.Sounds {
		if !licensedAudio(s.Path) || seen[s.Path] {
			continue
		}
		seen[s.Path] = true
		a := b.AudioPacks[s.Path]
		suffix := ".pack"
		if a.Path != "audio.pack" {
			n++
			suffix = fmt.Sprintf("-%d.pack", n)
		}
		if a.Path != "audio"+suffix || b.Transcoded[s.Path] != "" || deferred[s.Path] && suffix == ".pack" {
			return fmt.Errorf("音声パックの設定が不正です: %s", s.Path)
		}
		if f := a.Fallback; f != nil && (f.Path != "audio-fallback"+suffix || f.Fallback != nil) {
			return fmt.Errorf("互換音声パックが不正です")
		}
		for p := &a; p != nil; p = p.Fallback {
			if ends[p.Path] == 0 {
				ends[p.Path] = 8
			}
			if p.Offset != ends[p.Path] || p.Length <= 0 || p.Offset+p.Length <= p.Offset {
				return fmt.Errorf("音声の範囲が不正です: %s", s.Path)
			}
			ends[p.Path] += p.Length
		}
	}
	if len(seen) != len(b.AudioPacks) {
		return fmt.Errorf("未使用の外部音源があります")
	}
	for name, end := range ends {
		dest := exportAssetPath(out, name)
		st, err := os.Lstat(dest)
		if err != nil || !st.Mode().IsRegular() || st.Size() != end {
			return fmt.Errorf("音声パックのサイズが不正です: %s", name)
		}
		f, err := os.Open(dest)
		if err != nil {
			return err
		}
		var h [8]byte
		_, err = io.ReadFull(f, h[:])
		f.Close()
		if err != nil || string(h[:]) != audioMagic {
			return fmt.Errorf("音声パックのヘッダーが不正です: %s", name)
		}
	}
	return nil
}
