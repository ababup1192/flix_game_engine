package soundbank

// FourDesigns keeps the order of the letters stable across exports.
type Design struct {
	Label  string
	Voices []obj
	Wet    float64
}

type Audition struct {
	Preset
	Designs [4]Design
}

func FourDesigns() []Audition {
	clip := func(id string, at, ms, speed, level, pan float64) obj {
		return obj{"at": at, "pan": pan, "ops": []obj{{"sample": obj{"id": "fs" + id, "ms": ms, "speed": speed, "amp": level}}}}
	}
	strike := func(id string, speed float64) obj { return clip(id, 0, 1400, speed, .72, 0) }
	sweep := func(at, ms, hz, to, amp, pan float64) obj {
		return obj{"at": at, "pan": pan, "ops": []obj{
			{"osc": obj{"wave": "sine", "hz": hz, "to_hz": to, "ms": ms, "amp": amp}},
			{"adsr": obj{"attack_ms": 3, "decay_ms": ms * .55, "release_ms": ms * .42, "sustain": .12}},
		}}
	}
	scatter := func(id string, at, ms, width, density, speed, amp, pan float64) obj {
		return obj{"at": at, "pan": pan, "ops": []obj{{"grains": obj{"id": "fs" + id, "seed": 71, "ms": ms, "speed": speed, "amp": amp, "grain_ms": width, "density": density, "spread": .68}}, {"adsr": obj{"attack_ms": 8, "decay_ms": ms * .31, "sustain": .57, "release_ms": ms * .52}}}}
	}
	ring := func(mat string, at, hz, ms, amp float64) obj {
		return obj{"at": at, "ops": []obj{{"modal": obj{"material": mat, "ms": ms, "hz": hz, "amp": amp}}}}
	}
	makeDesign := func(label string, wet float64, v ...obj) Design { return Design{label, v, wet} }
	var out []Audition
	add := func(id string, a, b, c, d Design) {
		for _, p := range Catalog {
			if p.ID == id {
				out = append(out, Audition{p, [4]Design{a, b, c, d}})
				return
			}
		}
		panic("missing sound preset: " + id)
	}
	add("ice",
		makeDesign("薄氷の亀裂", .04, strike("135446", 1.04), clip("262634", 164, 322, 1.34, .22, .36)),
		makeDesign("氷塊の破砕", .12, strike("267573", .76), clip("135445", 52, 733, 1.13, .27, -.3), sweep(0, 184, 151, 55, .17, 0)),
		makeDesign("結晶の連鎖", .23, strike("422633", 1.54), scatter("267573", 45, 736, 44, 47, 1.77, .23, .36), ring("glass", 32, 932, 540, .21), ring("glass", 128, 1397, 617, .2), ring("glass", 225, 1864, 689, .17)),
		makeDesign("足元から凍結", .16, strike("135445", .87), clip("135446", 334, 701, 1.31, .45, .27), sweep(2, 382, 233, 101, .085, 0), scatter("262632", 123, 850, 82, 37, 1.26, .26, -.42)))
	add("shield",
		makeDesign("光のドーム", .24, sweep(0, 280, 143, 587, .24, 0), clip("429525", 44, 1260, 1.28, .51, .16), ring("glass", 140, 587, 880, .36), ring("glass", 167, 880, 734, .24)),
		makeDesign("電磁バリア", .09, clip("232841", 0, 402, .82, .52, 0), sweep(0, 185, 122, 742, .19, -.1), sweep(90, 573, 368, 370, .088, .2), scatter("232841", 154, 525, 41, 68, .68, .23, -.34)),
		makeDesign("重装シールド", .12, strike("383728", .54), clip("394338", 8, 370, .79, .46, .15), sweep(0, 216, 184, 49, .27, 0), ring("steel", 59, 157, 781, .22)),
		makeDesign("水晶の加護", .29, strike("433596", .78), clip("427823", 0, 404, 1.46, .24, -.19), ring("glass", 66, 698, 745, .2), ring("glass", 121, 1047, 761, .16), ring("glass", 193, 1397, 882, .12)))
	add("stone",
		makeDesign("岩盤の崩落", .17, strike("344438", .59), clip("164764", 92, 1881, .73, .71, -.19), scatter("164747", 266, 1468, 147, 28, .64, .36, .43), sweep(2, 421, 104, 39, .21, 0)),
		makeDesign("小石のなだれ", .055, clip("164764", 0, 1880, 1.14, .66, .15), scatter("364702", 123, 1282, 79, 35, 1.03, .3, -.35), clip("364702", 1124, 310, .95, .16, .48)),
		makeDesign("一撃で粉砕", .08, strike("164747", 1.21), clip("344438", 2, 605, .82, .57, 0), sweep(0, 158, 175, 41, .24, 0), clip("364702", 208, 311, 1.15, .28, .32)),
		makeDesign("巨岩の連続落下", .21, clip("344438", 0, 560, .48, .82, -.25), clip("164747", 126, 1044, .75, .43, .18), clip("344438", 422, 744, .64, .6, .29), clip("344438", 728, 680, .87, .32, -.16), scatter("164764", 738, 1200, 191, 21, .61, .43, .3)))
	add("metal",
		makeDesign("金床の一打", .075, strike("363169", 1)),
		makeDesign("重い鋼板", .16, strike("383728", .63), clip("363169", 12, 817, .65, .27, .19), ring("steel", 0, 165, 905, .15)),
		makeDesign("刃の交差", .13, clip("394338", 0, 721, 1.32, .6, -.22), clip("363169", 103, 494, 1.41, .45, .24)),
		makeDesign("硬い金属の余韻", .23, strike("383728", 1.08), clip("271655", 6, 1346, .71, .18, .13), ring("steel", 2, 466, 1260, .12)))
	steps := func(name, x, y, z string, spacing, speed, bed float64) Design {
		return makeDesign(name, .018, clip(x, 0, 342, speed, .71, -.14), clip(y, spacing, 351, speed*.96, .67, .14),
			clip(z, 34, 221, 1.2, bed, -.24), clip(z, spacing+41, 245, 1.05, bed, .28),
			sweep(3, 105, 118, 59, .058, 0), sweep(spacing+2, 94, 121, 61, .05, 0))
	}
	add("grass", steps("芝生を軽快に", "426315", "426315", "347557", 346, 1.14, .15),
		steps("濡れた草地", "127955", "127955", "426315", 471, .94, .19),
		steps("乾いた草と落ち葉", "321671", "326457", "347557", 436, 1.03, .24),
		steps("深い草むら", "347557", "426315", "321671", 566, .81, .48))
	add("reload",
		makeDesign("短いスライド", .025, clip("325157", 0, 885, 1.15, .71, 0), clip("94122", 302, 165, 1.12, .26, .13)),
		makeDesign("弾倉を交換", .055, clip("94122", 0, 170, 1.04, .64, -.14), clip("403542", 135, 301, 1.27, .48, .1), clip("94122", 539, 241, .72, .75, .08), clip("325157", 723, 485, 1.26, .72, 0)),
		makeDesign("ラチェット式", .034, clip("333613", 0, 412, 1.62, .5, -.11), clip("433598", 361, 301, 1.43, .63, .16), clip("94122", 653, 170, 1, .69, 0)),
		makeDesign("重いボルト", .107, clip("433598", 0, 486, .73, .69, 0), clip("403542", 405, 470, .75, .48, .08), clip("383728", 742, 325, .88, .52, 0)))
	add("ricochet",
		makeDesign("鋭い反射", .08, clip("363169", 0, 152, 1.78, .57, 0), clip("390775", 28, 316, 1.48, .48, .58), sweep(11, 211, 2700, 904, .113, .32)),
		makeDesign("遠くへ抜ける音", .21, clip("421094", 0, 682, .88, .66, -.28), clip("427823", 59, 594, 1.27, .45, .47), sweep(51, 534, 1752, 510, .059, .35)),
		makeDesign("二段跳弾", .091, clip("383728", 0, 141, 1.76, .62, -.44), clip("363169", 146, 196, 1.48, .41, .49), clip("423792", 161, 406, 1.62, .34, .29), sweep(147, 283, 2217, 640, .074, .5)),
		makeDesign("擦過と金属の響き", .12, clip("394338", 0, 310, 1.79, .68, -.18), clip("421094", 105, 428, 1.35, .47, .44), ring("steel", 15, 1175, 491, .14)))
	add("blast",
		makeDesign("近距離の衝撃", .07, clip("414515", 0, 1490, 1.38, .74, 0), clip("344438", 1, 440, .72, .45, 0), sweep(1, 230, 179, 42, .29, 0)),
		makeDesign("遠雷のような轟音", .17, clip("397952", 0, 3110, .88, .67, -.17), clip("372086", 97, 2840, .91, .37, .35)),
		makeDesign("瓦礫を巻き込む爆風", .114, clip("399656", 0, 2070, 1.16, .72, 0), clip("164747", 92, 936, .74, .39, .21), scatter("164764", 283, 1462, 126, 29, .84, .33, -.34), sweep(4, 337, 137, 37, .21, 0)),
		makeDesign("二段爆発", .18, clip("372086", 0, 993, 1.43, .61, -.27), clip("414515", 329, 2570, .86, .82, .18), sweep(337, 410, 112, 39, .27, 0)))
	return out
}
