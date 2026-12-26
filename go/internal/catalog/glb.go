package catalog

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
)

// glbNode は .glb の node 1 つ。under は、親から根までの node の名前。
type glbNode struct {
	name  string
	mesh  bool
	under []string
}

// glbNodes は .glb の、名前のある node。
func glbNodes(root, rel string) ([]glbNode, error) {
	b, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(rel)))
	if err != nil {
		return nil, fmt.Errorf("%s を読めない: %w", rel, err)
	}
	const head = 20 // 12 バイトの頭と、最初の塊（JSON）の長さと種類
	if len(b) < head || string(b[:4]) != "glTF" || string(b[16:20]) != "JSON" {
		return nil, fmt.Errorf("%s は .glb でない", rel)
	}
	n := int(binary.LittleEndian.Uint32(b[12:16]))
	if n > len(b)-head {
		return nil, fmt.Errorf("%s は途中で切れている", rel)
	}
	var g struct {
		Nodes []struct {
			Name     string `json:"name"`
			Mesh     *int   `json:"mesh"`
			Children []int  `json:"children"`
		} `json:"nodes"`
	}
	if err := json.Unmarshal(b[head:head+n], &g); err != nil {
		return nil, fmt.Errorf("%s の JSON を読めない: %w", rel, err)
	}
	parent := map[int]int{}
	for i, x := range g.Nodes {
		for _, c := range x.Children {
			parent[c] = i
		}
	}
	var nodes []glbNode
	for i, x := range g.Nodes {
		if x.Name == "" {
			continue
		}
		n := glbNode{name: x.Name, mesh: x.Mesh != nil}
		// 親をたどる回数を node の数で切る。壊れた glb の輪で止まらなくなるため。
		for up, ok := parent[i]; ok && up < len(g.Nodes) && len(n.under) < len(g.Nodes); up, ok = parent[up] {
			n.under = append(n.under, g.Nodes[up].Name)
		}
		nodes = append(nodes, n)
	}
	return nodes, nil
}

func namesOf(nodes []glbNode) []string {
	var names []string
	for _, n := range nodes {
		names = append(names, n.name)
	}
	return names
}
