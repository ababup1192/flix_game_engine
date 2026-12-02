package gates

import "testing"

// コア数を超えた load だけを混みとして知らせる。
func TestBusyNoteOnlyAboveCores(t *testing.T) {
	if BusyNote(12, 12) != "" {
		t.Error("コア数ちょうどで混みと言った")
	}
	if BusyNote(27, 12) == "" {
		t.Error("コア数の 2 倍で混みと言わない")
	}
}

// sysctl の {} 付きの形と /proc/loadavg の形の頭の数を読む。
func TestFirstFloatReadsBothShapes(t *testing.T) {
	for _, s := range []string{"26.51 26.68 28.69", "26.51 26.68 28.69 3/900 123\n"} {
		if v, ok := firstFloat(s); !ok || v != 26.51 {
			t.Errorf("%q → %v %v", s, v, ok)
		}
	}
}
