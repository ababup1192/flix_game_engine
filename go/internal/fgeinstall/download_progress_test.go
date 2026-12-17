package fgeinstall

import (
	"bytes"
	"io"
	"strings"
	"testing"
)

func TestDownloadProgress(t *testing.T) {
	for _, tt := range []struct {
		size int64
		want string
	}{{2e6, "2.0 / 2.0 MB (100%)"}, {-1, "2.0 MB"}} {
		var out bytes.Buffer
		r := downloadBody{ReadCloser: io.NopCloser(strings.NewReader(strings.Repeat("a", 2e6))), total: tt.size, out: &out}
		n, err := io.Copy(io.Discard, &r)
		if err != nil || n != 2e6 || !strings.HasSuffix(out.String(), tt.want+"\n") {
			t.Fatalf("n=%d err=%v progress=%q", n, err, out.String())
		}
	}
}
