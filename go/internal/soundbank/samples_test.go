package soundbank

import (
	"bytes"
	"crypto/sha256"
	"encoding/csv"
	"fmt"
	"testing"
)

func TestSampleProvenance(t *testing.T) {
	rows, err := csv.NewReader(bytes.NewReader(SampleIndex)).ReadAll()
	if err != nil {
		t.Fatal(err)
	}
	files, err := samples.ReadDir("samples")
	if err != nil {
		t.Fatal(err)
	}
	if len(rows) != len(files)+1 || len(files) < 300 {
		t.Fatalf("台帳 %d 行、素材 %d 個", len(rows), len(files))
	}
	seen := map[string]bool{}
	for _, row := range rows[1:] {
		data, err := Sample(row[0])
		if err != nil {
			t.Fatal(err)
		}
		digest := fmt.Sprintf("%x", sha256.Sum256(data))
		if seen[digest] || row[9] != digest || row[6] != "CC0-1.0" || row[4] == "" || row[5] == "" {
			t.Errorf("素材 %s の出典・重複・チェックサムを確認してください", row[0])
		}
		seen[digest] = true
	}
}
