package cdp

import (
	"bufio"
	"encoding/base64"
	"encoding/json"
	"io"
	"net"
	"strings"
	"testing"
	"testing/synctest"
	"time"
)

func TestWaitReadyUsesCaptureDeadline(t *testing.T) {
	for _, wait := range []time.Duration{time.Second, 10 * time.Second} {
		t.Run(wait.String(), func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				done := make(chan struct{})
				defer func() { <-done }()
				cli, srv := net.Pipe()
				defer cli.Close()
				defer srv.Close()
				c := &client{ws: &wsConn{conn: cli, r: bufio.NewReader(cli)}}
				go func() {
					defer close(done)
					s := &wsConn{conn: srv, r: bufio.NewReader(srv)}
					if _, _, _, err := s.readFrame(); err != nil {
						return
					}
					time.Sleep(6 * time.Second)
					srv.Write(serverFrame(1, true, []byte(`{"id":1,"result":{"result":{"value":{"ready":true}}}}`)))
				}()
				start := time.Now()
				err := waitReady(c, wait)
				if (err != nil) != (wait < 6*time.Second) || time.Since(start) != min(wait, 6*time.Second) {
					t.Fatalf("wait %v, elapsed %v, err %v", wait, time.Since(start), err)
				}
			})
		})
	}
}

func TestAcceptKeyMatchesRFC6455Example(t *testing.T) {
	if got := acceptKey("dGhlIHNhbXBsZSBub25jZQ=="); got != "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=" {
		t.Fatalf("got %q", got)
	}
}

// serverFrame はサーバーから送る（マスクの無い）フレームを組む。
func serverFrame(opcode byte, fin bool, payload []byte) []byte {
	b0 := opcode
	if fin {
		b0 |= 0x80
	}
	n := len(payload)
	var head []byte
	switch {
	case n < 126:
		head = []byte{b0, byte(n)}
	case n <= 0xFFFF:
		head = []byte{b0, 126, byte(n >> 8), byte(n)}
	default:
		head = []byte{b0, 127, 0, 0, 0, 0, byte(n >> 24), byte(n >> 16), byte(n >> 8), byte(n)}
	}
	return append(head, payload...)
}

func TestReadMessageJoinsFragmentsAndAnswersPing(t *testing.T) {
	cli, srv := net.Pipe()
	defer cli.Close()
	defer srv.Close()
	c := &wsConn{conn: cli, r: bufio.NewReader(cli)}
	big := strings.Repeat("x", 70000)
	go func() {
		srv.Write(serverFrame(0x9, true, []byte("hi")))
		pong := make([]byte, 2+4+2)
		io.ReadFull(srv, pong)
		srv.Write(serverFrame(0x1, false, []byte("ab")))
		srv.Write(serverFrame(0x0, true, []byte(big)))
	}()
	msg, err := c.readMessage()
	if err != nil {
		t.Fatal(err)
	}
	if string(msg) != "ab"+big {
		t.Fatalf("len %d", len(msg))
	}
}

func TestWriteTextIsMaskedAndDecodable(t *testing.T) {
	cli, srv := net.Pipe()
	defer cli.Close()
	defer srv.Close()
	c := &wsConn{conn: cli, r: bufio.NewReader(cli)}
	payload := []byte(strings.Repeat("y", 300))
	go c.writeText(payload)
	s := &wsConn{conn: srv, r: bufio.NewReader(srv)}
	fin, op, got, err := s.readFrame()
	if err != nil || !fin || op != 0x1 || string(got) != string(payload) {
		t.Fatalf("fin=%v op=%d err=%v len=%d", fin, op, err, len(got))
	}
}

func payloadJSON(t *testing.T, w, h int, pix []byte, origin string) json.RawMessage {
	t.Helper()
	raw, _ := json.Marshal(pixelPayload{Width: w, Height: h, RGBA: base64.StdEncoding.EncodeToString(pix), Origin: origin})
	return raw
}

func TestDecodePayloadFlipsBottomLeftRows(t *testing.T) {
	pix := []byte{1, 1, 1, 255, 2, 2, 2, 255}
	img, _, err := decodePayload(payloadJSON(t, 1, 2, pix, ""))
	if err != nil {
		t.Fatal(err)
	}
	if img.Pix[0] != 2 {
		t.Fatalf("top row = %d, want the last row of readPixels", img.Pix[0])
	}
}

func TestDecodePayloadKeepsTopLeftRows(t *testing.T) {
	pix := []byte{1, 1, 1, 255, 2, 2, 2, 255}
	img, _, err := decodePayload(payloadJSON(t, 1, 2, pix, "top-left"))
	if err != nil {
		t.Fatal(err)
	}
	if img.Pix[0] != 1 {
		t.Fatalf("top row = %d", img.Pix[0])
	}
}

func TestDecodePayloadRejectsWrongLength(t *testing.T) {
	if _, _, err := decodePayload(payloadJSON(t, 2, 2, []byte{0, 0, 0, 0}, "")); err == nil {
		t.Fatal("want error")
	}
}

func TestDecodePayloadRejectsNull(t *testing.T) {
	if _, _, err := decodePayload(json.RawMessage("null")); err == nil {
		t.Fatal("want error")
	}
}
