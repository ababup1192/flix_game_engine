package agenteval

import (
	"strings"
	"testing"

	"github.com/ababup1192/flix_game_engine/go/internal/agentdocs"
)

func TestFilterTopicsKeepsCommonAndOwnTopicTasks(t *testing.T) {
	jobs := []job{
		{"engine", Task{ID: "common"}},
		{"engine", Task{ID: "voxel", Topics: []string{"3d"}}},
		{"engine", Task{ID: "novel-only", Topics: []string{"novel"}}},
		{"engine", Task{ID: "named", Topics: []string{"novel"}}},
	}
	kept, skipped := filterTopics(jobs, agentdocs.StampTopics("topics=3d,web."), map[string]bool{"named": true})
	var ids []string
	for _, j := range kept {
		ids = append(ids, j.task.ID)
	}
	if strings.Join(ids, " ") != "common voxel named" || skipped != 1 {
		t.Errorf("残った %v・飛ばした %d", ids, skipped)
	}
}

func TestFilterTopicsKeepsAllWhenGameHasAllTopics(t *testing.T) {
	jobs := []job{{"engine", Task{ID: "novel-only", Topics: []string{"novel"}}}}
	if kept, _ := filterTopics(jobs, agentdocs.Choice{All: true}, nil); len(kept) != 1 {
		t.Error("全部の分野のゲームでお題を外した")
	}
}
