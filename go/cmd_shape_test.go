package main

import (
	"reflect"
	"testing"
)

func TestShapeFocusCanBeRepeated(t *testing.T) {
	o, err := parseShapeArgs([]string{"--focus", "HANDSET", "--focus", "PHONE", "a.shape.json"})
	if err != nil || !reflect.DeepEqual(o.Focus, []string{"HANDSET", "PHONE"}) {
		t.Fatalf("focus %v err %v", o.Focus, err)
	}
}

func TestShapeFocusWithoutNameIsAnError(t *testing.T) {
	if _, err := parseShapeArgs([]string{"a.shape.json", "--focus"}); err == nil {
		t.Fatal("--focus の後に名前が無いのに通った")
	}
}
