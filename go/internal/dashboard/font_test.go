package dashboard

import (
	"os"
	"path/filepath"
	"testing"
)

func TestGameCardSaysTheFontIsProvisional(t *testing.T) {
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, "project.json"), []byte(`{"fonts": [{"name": "default", "provisional": true}]}`), 0o644)
	scan := (&Server{}).scanGame(dir)
	<-scan.done
	if !scan.card.FontProvisional {
		t.Errorf("%+v", scan.card)
	}
}
