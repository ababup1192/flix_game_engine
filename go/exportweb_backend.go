package main

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
)

// WhyNot: 未指定のゲームと旧版の fpkg では、従来どおり両方のバックエンドを残す。
func resolveWebGL2Only(raw json.RawMessage) (bool, error) {
	if len(raw) == 0 {
		return false, nil
	}
	var cfg struct {
		Backend *string `json:"backend"`
	}
	if err := json.Unmarshal(raw, &cfg); err != nil {
		return false, fmt.Errorf("project.json の web.backend を読めません: %w", err)
	}
	if cfg.Backend == nil || *cfg.Backend == "auto" {
		return false, nil
	}
	if *cfg.Backend == "webgl2" {
		return true, nil
	}
	return false, fmt.Errorf("project.json の web.backend は auto または webgl2 を指定してください（指定値 %q）", *cfg.Backend)
}

const webLayerSource = "src/engine_web/WebLayer.flix"

// WhyNot: 共有の fpkg を編集しない。Flix が特殊化する前にゲーム別のコピーで分岐を固定する。
func copyWebPackage(src, dst string, webGL2Only bool) error {
	if !webGL2Only {
		return copyFile(src, dst)
	}
	r, err := zip.OpenReader(src)
	if err != nil {
		return err
	}
	defer r.Close()
	data, err := r.Open(webLayerSource)
	if err != nil {
		return fmt.Errorf("Web 書き出しの %s がありません: %w", webLayerSource, err)
	}
	defer data.Close()
	code, err := io.ReadAll(data)
	if err != nil {
		return err
	}
	marker := []byte("def buildWebGpu(): Bool = true")
	if bytes.Count(code, marker) != 1 {
		return fmt.Errorf("このエンジンは WebGL2 専用の書き出しに対応していません。エンジンを更新するか、web.backend を auto に戻してください")
	}
	code = bytes.Replace(code, marker, []byte("def buildWebGpu(): Bool = false"), 1)
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	for _, file := range r.File {
		if file.Name != webLayerSource {
			if err := zw.Copy(file); err != nil {
				return err
			}
			continue
		}
		w, err := zw.CreateHeader(&zip.FileHeader{Name: file.Name, Method: zip.Deflate, Modified: file.Modified})
		if err != nil {
			return err
		}
		if _, err = w.Write(code); err != nil {
			return err
		}
	}
	if err := zw.Close(); err != nil {
		return err
	}
	return os.WriteFile(dst, buf.Bytes(), 0644)
}
