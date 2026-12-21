package dashboard

import (
	"net/http/httptest"
	"strings"
	"testing"
)

func TestStudioRoutes(t *testing.T) {
	s := NewServer(8790, nil, nil, nil)
	const root = "http://127.0.0.1:8790"
	for _, tc := range []struct {
		method, path, body string
		want               int
	}{
		{"GET", "/_studio", "", 200}, {"GET", "/_api/studio/catalog", "", 200},
		{"GET", "/_api/studio/render", "", 405}, {"POST", "/_api/studio/render", `{"id":"coin","script":"invalid"}`, 400},
		{"POST", "/_api/studio/render", `{"id":"coin","a":{"pitch":500}}`, 400},
		{"POST", "/_api/studio/render", `{"id":"jump","a":{"pitch":1,"seed":1,"duration":1},"b":{"pitch":1,"seed":2,"duration":1}}`, 200},
	} {
		req := httptest.NewRequest(tc.method, root+tc.path, strings.NewReader(tc.body))
		req.Header.Set("Origin", root)
		w := httptest.NewRecorder()
		s.ServeHTTP(w, req)
		if w.Code != tc.want {
			t.Errorf("%s %s: %d want %d", tc.method, tc.path, w.Code, tc.want)
		}
	}
}
