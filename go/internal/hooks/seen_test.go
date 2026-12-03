package hooks

import "testing"

func TestHookNoticeIsClaimedOncePerSession(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	root := tempRootWithRules(t)
	if !ClaimHookNotice(root, "S1") {
		t.Fatal("hook のマーカーが無ければ 1 回目は知らせる")
	}
	if ClaimHookNotice(root, "S1") {
		t.Error("同じセッションでは 2 回知らせない")
	}
	if !ClaimHookNotice(root, "S2") {
		t.Error("別のセッションは別に数える")
	}
}

func TestHookNoticeIsQuietWhenHooksRan(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	root := tempRootWithRules(t)
	MarkSeen(root, "S1")
	if ClaimHookNotice(root, "S1") {
		t.Error("hook が走ったセッションには知らせない")
	}
	if !ClaimHookNotice(root, "S2") {
		t.Error("別のセッションのマーカーでは黙らない")
	}
}

func TestHookNoticeNeedsASession(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	root := tempRootWithRules(t)
	if ClaimHookNotice(root, "") {
		t.Error("session が取れない時は知らせない（Codex など）")
	}
	MarkSeen(root, "")
}

func TestHookNoticeIsQuietWithoutRules(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	if ClaimHookNotice(t.TempDir(), "S1") {
		t.Error("規約が読めない根では黙る")
	}
}
