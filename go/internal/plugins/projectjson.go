package plugins

import (
	"bytes"
	"encoding/json"
	"fmt"
)

type member struct {
	key string
	raw json.RawMessage
}

// withPlugins は project.json の plugins へ names のうち無い物を足し、足した名前と全文を返す（足す物が無ければ全文は src のまま）。
// WhyNot: map に読み直さない — 欄の順と他の欄の字（コメント欄・字下げ）を変えず、plugins の 1 欄だけの差にするため。
func withPlugins(src []byte, names []string) (added []string, out []byte, err error) {
	members, err := readMembers(src)
	if err != nil {
		return nil, nil, err
	}
	idx := -1
	var list []string
	for i, m := range members {
		if m.key == "plugins" {
			idx = i
			if err := json.Unmarshal(m.raw, &list); err != nil {
				return nil, nil, fmt.Errorf("plugins は名前の配列にしてください: %v", err)
			}
		}
	}
	have := map[string]bool{}
	for _, n := range list {
		have[n] = true
	}
	for _, n := range names {
		if !have[n] {
			list = append(list, n)
			have[n] = true
			added = append(added, n)
		}
	}
	if len(added) == 0 {
		return nil, src, nil
	}
	raw, _ := json.Marshal(list)
	if idx >= 0 {
		members[idx].raw = raw
	} else {
		at := len(members)
		for i, m := range members {
			if m.key == "agentDocs" {
				at = i + 1
			}
		}
		tail := append([]member{{"plugins", raw}}, members[at:]...)
		members = append(members[:at:at], tail...)
	}
	var buf bytes.Buffer
	buf.WriteString("{\n")
	for i, m := range members {
		k, _ := json.Marshal(m.key)
		buf.WriteString("  ")
		buf.Write(k)
		buf.WriteString(": ")
		buf.Write(m.raw)
		if i < len(members)-1 {
			buf.WriteString(",")
		}
		buf.WriteString("\n")
	}
	buf.WriteString("}\n")
	return added, buf.Bytes(), nil
}

func readMembers(src []byte) ([]member, error) {
	dec := json.NewDecoder(bytes.NewReader(src))
	if t, err := dec.Token(); err != nil || t != json.Delim('{') {
		return nil, fmt.Errorf("オブジェクトではありません")
	}
	var out []member
	for dec.More() {
		t, err := dec.Token()
		if err != nil {
			return nil, err
		}
		key, ok := t.(string)
		if !ok {
			return nil, fmt.Errorf("キーが文字列ではありません")
		}
		var raw json.RawMessage
		if err := dec.Decode(&raw); err != nil {
			return nil, err
		}
		out = append(out, member{key, raw})
	}
	return out, nil
}
