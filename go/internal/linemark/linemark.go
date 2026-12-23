// Package linemark は、同時に流れる物の出力を行ごとに名前を付けて混ざらないように出す（tasks の並列・テープの録画）。
package linemark

import (
	"bytes"
	"io"
	"sync"
)

// Writer は行の頭に Mark を付けて Out へ出す。Mu は同じ Out へ出す Writer どうしで共有する。
type Writer struct {
	Out  io.Writer
	Mu   *sync.Mutex
	Mark string
	mu   sync.Mutex
	buf  []byte
}

func (w *Writer) Write(p []byte) (int, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.buf = append(w.buf, p...)
	for {
		i := bytes.IndexByte(w.buf, '\n')
		if i < 0 {
			return len(p), nil
		}
		w.line(w.buf[:i])
		w.buf = w.buf[i+1:]
	}
}

// Flush は改行で終わっていない残りを出す。
func (w *Writer) Flush() {
	w.mu.Lock()
	defer w.mu.Unlock()
	if len(w.buf) > 0 {
		w.line(w.buf)
		w.buf = nil
	}
}

func (w *Writer) line(b []byte) {
	w.Mu.Lock()
	defer w.Mu.Unlock()
	_, _ = w.Out.Write(append(append([]byte(w.Mark), b...), '\n'))
}
