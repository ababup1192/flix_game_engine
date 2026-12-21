package dashboard

import (
	_ "embed"
	"encoding/json"
	"io"
	"net/http"
	"sync"

	"github.com/ababup1192/flix_game_engine/go/internal/snd"
	"github.com/ababup1192/flix_game_engine/go/internal/soundbank"
)

//go:embed studio.html
var studioPage []byte

//go:embed four.html
var fourPage []byte

var fourBank = sync.OnceValues(func() ([]byte, error) {
	bank, err := snd.RenderFour()
	if err != nil {
		return nil, err
	}
	return json.Marshal(bank)
})

// 連続ドラッグで古いリクエストが残っても、同時に大量の PCM を抱えない。
var studioSlots = make(chan struct{}, 2)

func serveStudio(w http.ResponseWriter, r *http.Request) {
	switch r.URL.Path {
	case "/_api/studio/samples.csv":
		w.Header().Set("Content-Type", "text/csv; charset=utf-8")
		w.Header().Set("Content-Disposition", "attachment; filename=samples.csv")
		w.Write(soundbank.SampleIndex)
	case "/_api/studio/four":
		data, err := fourBank()
		if err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		w.Write(data)
	case "/_api/studio/hybrid":
		writeJSON(w, soundbank.HybridCatalog)
	case "/_api/studio/catalog":
		writeJSON(w, soundbank.Catalog)
	case "/_api/studio/render":
		if r.Method != http.MethodPost {
			http.Error(w, "POST だけです", 405)
			return
		}
		dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
		dec.DisallowUnknownFields()
		var q snd.StudioRequest
		if dec.Decode(&q) != nil || dec.Decode(new(any)) != io.EOF {
			http.Error(w, "音の設定を確認してください", 400)
			return
		}
		select {
		case studioSlots <- struct{}{}:
			defer func() { <-studioSlots }()
		case <-r.Context().Done():
			return
		}
		if r.Context().Err() != nil {
			return
		}
		pair, err := q.Render()
		if err != nil {
			http.Error(w, err.Error(), 400)
			return
		}
		writeJSON(w, pair)
	default:
		http.NotFound(w, r)
	}
}
