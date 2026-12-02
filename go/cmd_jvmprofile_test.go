package main

import (
	"strings"
	"testing"
	"time"
)

func TestParseJvmProfileArgsTakesCommandAfterDashDash(t *testing.T) {
	o, err := parseJvmProfileArgs([]string{"--top", "5", "--thread", "main", "--interval", "20ms", "--", "make", "-C", "x", "SHOT=title"})
	if err != nil {
		t.Fatal(err)
	}
	if o.Top != 5 || o.Thread != "main" || o.Interval != 20*time.Millisecond || strings.Join(o.Command, " ") != "make -C x SHOT=title" {
		t.Fatalf("%+v", o)
	}
}

func TestParseJvmProfileArgsNeedsCommand(t *testing.T) {
	if _, err := parseJvmProfileArgs([]string{"--top", "5"}); err == nil {
		t.Fatal("コマンドが無いのに通った")
	}
	if _, err := parseJvmProfileArgs([]string{"make", "test"}); err == nil {
		t.Fatal("-- 無しで通った")
	}
}

func TestJvmProfileEnvAppendsToExistingJavaToolOptions(t *testing.T) {
	env := jvmProfileEnv([]string{"A=1", "JAVA_TOOL_OPTIONS=-Xmx2g"}, "/tmp/o", 10*time.Millisecond)
	var got string
	for _, e := range env {
		if v, ok := strings.CutPrefix(e, "JAVA_TOOL_OPTIONS="); ok {
			got = v
		}
	}
	if !strings.HasPrefix(got, "-Xmx2g -XX:StartFlightRecording=filename=/tmp/o/rec-%p.jfr,settings=profile") || !strings.Contains(got, "jdk.ExecutionSample#period=10ms") {
		t.Fatalf("JAVA_TOOL_OPTIONS=%s", got)
	}
	if strings.Count(strings.Join(env, "\n"), "JAVA_TOOL_OPTIONS=") != 1 {
		t.Fatalf("JAVA_TOOL_OPTIONS が重なった: %v", env)
	}
}

func TestJavaHomeFromSettingsReadsJavaHome(t *testing.T) {
	s := "Property settings:\n    file.encoding = UTF-8\n    java.home = /Library/Java/jdk-23/Contents/Home\n    java.version = 23.0.1\nopenjdk version \"23.0.1\"\n"
	if got := javaHomeFromSettings(s); got != "/Library/Java/jdk-23/Contents/Home" {
		t.Fatalf("got %q", got)
	}
	if got := javaHomeFromSettings("openjdk version \"23\"\n"); got != "" {
		t.Fatalf("java.home が無いのに %q", got)
	}
}
