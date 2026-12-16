package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestComplexityProfileRecursive(t *testing.T) {
	dir := t.TempDir()
	file := func(name, data string) string {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
		return p
	}
	key := "$pkg$github$ababup1192$flix_game_engine.A.Def$go$123::invoke@caller"
	names := file("classes.names", string([]byte{1, byte(len(key) + 3), 1, 3, byte(len(key))})+key+"\x02\x01\x00")
	profile := file("run.cpuprofile", `{"nodes":[
 {"id":1,"children":[2,5],"callFrame":{"functionName":"(root)"}},
 {"id":2,"children":[3],"callFrame":{"functionName":"wasm-function[3]"}},
 {"id":3,"children":[4],"callFrame":{"functionName":"A.Def$go::staticApply"}},
 {"id":4,"callFrame":{"functionName":"B.Def$work::apply"}},
 {"id":5,"callFrame":{"functionName":"(idle)"}}],
 "samples":[3,4,5,2],"timeDeltas":[15000,2000,4000,8000]}`)
	report := file("run.json", `{"raf":{"cpuFrames":2},"profiledBusyMs":6}`)
	owners, e := loadProfileOwners(profile, names, report, "work", map[string]costRow{"A.go": {}})
	if e != nil || owners["A.go"].SelfMS != 2 || owners["B.work"].SelfMS != 0 {
		t.Fatal(owners, e)
	}
	times, err := loadComplexityProfile(profile, names, report)
	if err != nil {
		t.Fatal(err)
	}
	if times["A.go"] != (complexityTime{1, 3}) || times["B.work"] != (complexityTime{2, 2}) {
		t.Fatal(times)
	}
	bad := file("bad.json", `{"raf":{"cpuFrames":2},"profiledBusyMs":10}`)
	if _, err = loadComplexityProfile(profile, names, bad); err == nil {
		t.Fatal("別計測の時間を受理")
	}
	if _, err = loadComplexityProfile(profile, file("bad.names", "\x01\x05\x03"), report); err == nil {
		t.Fatal("不完全な関数表を受理")
	}
}

func TestComplexityProfileUnknownNode(t *testing.T) {
	var p complexitySamples
	p.Samples = []int{1, 1}
	p.TimeDeltas = []int{0, 1000}
	if _, err := p.times(nil, 1, 1); err == nil {
		t.Fatal("未定義ノードを受理")
	}
}
