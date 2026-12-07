package docscaffold

import (
	"fmt"
	"strings"
)

// Doc は 1 つの Doc の名前。Name は型の名前（Game）、ID は欄・docId・JSON の名前（game）、Prefix は JSON のファイル名の頭（mygame）。
type Doc struct {
	Name, ID, Prefix string
	Fields           []Field
}

// Mod は Flix の mod 名。
func (d Doc) Mod() string { return d.Name + "Doc" }

// DocPath と SchemaPath は DocRow.docFile へ渡す置き場（ゲームの根からの相対）。
func (d Doc) DocPath() string    { return fmt.Sprintf("assets/%s.%s.json", d.Prefix, d.ID) }
func (d Doc) SchemaPath() string { return fmt.Sprintf("assets/%s.schema.json", d.ID) }

// Flix は src/doc/<Name>Doc.flix の中身。形は雛形（game-starter の GameDoc）と同じ。
func (d Doc) Flix() string {
	var b strings.Builder
	fmt.Fprintf(&b, "mod %s {\n    use fge::{%s}\n\n", d.Mod(), strings.Join(d.imports(), ", "))
	b.WriteString("    // WhyNot: record のまま外へ出さない。型検査が record を展開しないため enum で包む。\n")
	b.WriteString("    pub type alias Rec = {\n")
	for i, f := range d.Fields {
		fmt.Fprintf(&b, "        %s = %s%s\n", f.Key, fieldTypes[f.Type], comma(i, len(d.Fields)))
	}
	b.WriteString("    }\n    pub enum Doc(Rec)\n    pub def rec(d: Doc): Rec = match d { case Doc.Doc(r) => r }\n\n")
	fmt.Fprintf(&b, "    pub def file(): DocRow.DocFile[Doc] =\n        DocRow.docFile(spec(), defaultRec(), Doc.Doc, { doc = %s, schema = %s })\n\n",
		quote(d.DocPath()), quote(d.SchemaPath()))
	fmt.Fprintf(&b, "    // WhyNot: %s と別の値にしない（同じ値から出発する）。\n", d.DocPath())
	b.WriteString("    pub def defaults(): Doc = Doc.Doc(defaultRec())\n\n")
	b.WriteString("    def defaultRec(): Rec =\n")
	b.WriteString(d.defaultsBody())
	fmt.Fprintf(&b, "\n    def spec(): DocSpec.Spec[Rec] =\n        DocSpec.make(%s, List#{\n", quote(d.ID))
	for i, f := range d.Fields {
		fmt.Fprintf(&b, "%s%s\n", f.specLine(), comma(i, len(d.Fields)))
	}
	b.WriteString("        })\n}\n")
	return b.String()
}

func comma(i, n int) string {
	if i < n-1 {
		return ","
	}
	return ""
}

func (d Doc) imports() []string {
	uses := map[string]bool{"DocField": true, "DocSpec": true}
	for _, f := range d.Fields {
		switch f.Type {
		case "hex", "rgb":
			uses["Color"] = true
		case "vec2":
			uses["Vec2"] = true
		}
	}
	var out []string
	for _, n := range []string{"Color", "DocField", "DocSpec", "Vec2"} {
		if uses[n] {
			out = append(out, n)
		}
	}
	return out
}

func (d Doc) defaultsBody() string {
	var b strings.Builder
	for _, f := range d.Fields {
		if f.Type == "hex" {
			// WhyNot: 読めない色を黒や透明にしない（Color.hex は 6 桁でなければ None）。マゼンタにして直し忘れが目に見えるようにする。
			b.WriteString("        let hex = text -> Color.hex(text) |> Option.getWithDefault(Color.rgb(1.0, 0.0, 1.0));\n")
			break
		}
	}
	items := make([]string, len(d.Fields))
	for i, f := range d.Fields {
		items[i] = f.Key + " = " + f.Default
	}
	one := "        { " + strings.Join(items, ", ") + " }\n"
	if len(one) <= 120 {
		return b.String() + one
	}
	return b.String() + "        { " + strings.Join(items, ",\n          ") + " }\n"
}

// specLine は DocField 1 欄（range・label は次の行に続ける）。
func (f Field) specLine() string {
	line := fmt.Sprintf("            DocField.%s(%s, r -> r#%s, (v, r) -> { %s = v | r })", f.Type, quote(f.Key), f.Key, f.Key)
	var mods []string
	if f.HasRange {
		mods = append(mods, fmt.Sprintf("DocField.range(%s, %s)", num(f.Min), num(f.Max)))
	}
	if f.Label != "" {
		mods = append(mods, fmt.Sprintf("DocField.label(%s)", quote(f.Label)))
	}
	if len(mods) == 0 {
		return line
	}
	return line + "\n                |> " + strings.Join(mods, " |> ")
}

// ResLines は Res へ足す 3 行（型の欄・defaults・docRows の 1 行）。
func (d Doc) ResLines() (typeField, defaultsField, row string) {
	return d.ID + " = " + d.Mod() + ".Doc",
		d.ID + " = " + d.Mod() + ".defaults()",
		fmt.Sprintf("DocRow.docFileRow(%s, %s.file(), (d, r) -> { %s = d | r })", quote(d.ID), d.Mod(), d.ID)
}
