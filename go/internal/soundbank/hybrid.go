package soundbank

// HybridVoices keeps each layer explicit in the exported score so that a game
// can change the timing and material independently of the preset library.
func HybridVoices(id, side string, seed int, pitch, brightness, duration, mix float64) []map[string]any {
	synth := Voices(id, side, seed, pitch, brightness, duration)
	if mix == 0 {
		return synth
	}
	var layers []obj
	alt := side == "B"
	choose := func(a, b string) string {
		if alt {
			return b
		}
		return a
	}
	pick := func(a, b float64) float64 {
		if alt {
			return b
		}
		return a
	}
	state := uint32(seed) * 0x9e3779b9
	jitter := func() float64 { state = 1664525*state + 1013904223; return float64(state>>8)/16777216 - .5 }
	add := func(at, pan float64, src obj) {
		layers = append(layers, obj{"at": at * duration, "pan": pan, "ops": []obj{src, {"lowpass": obj{"hz": 3000 + 14000*brightness, "stages": 1}}}})
	}
	clip := func(file string, at, ms, speed, level, pan float64) {
		add(at, pan, obj{"sample": obj{"id": file, "ms": ms * duration, "speed": min(4., max(.25, speed*pitch*(1+.052*jitter()))), "amp": mix * level}})
	}
	grain := func(file string, at, ms, width, density, speed, level, pan float64) {
		add(at, pan, obj{"grains": obj{"id": file, "ms": ms * duration, "seed": 1 + (seed-1+len(layers)*71)%9999, "grain_ms": width, "density": density, "speed": speed * pitch, "spread": .54, "amp": mix * level}})
	}
	switch id {
	case "cursor":
		clip(choose("fs202909", "fs333575"), 0, pick(54, 86), pick(1.19, .92), .67, 0)
		clip(choose("impactwood_light02", "impactglass_light03"), 6, 53, 1.6, .14, 0)
	case "bow":
		clip(choose("fs336975", "fs336981"), 0, 215, pick(.85, 1.26), .45, 0)
		clip(choose("fs389690", "fs402262"), 26, 414, pick(1.3, .93), .55, .24)
		clip("impactplank_medium04", pick(342, 461), 172, 1.3, .18, -.12)
	case "ice":
		clip(choose("fs262635", "fs329744"), 0, 690, pick(.86, 1.32), .74, 0)
		grain(choose("fs262632", "fs177214"), 28, 675, 57, 43, 1.36, .38, -.36)
		clip(choose("fs262634", "impactglass_light01"), 238, 498, 1.15, .32, .45)
	case "shield":
		clip(choose("fs326848", "impactbell_heavy03"), 0, 879, pick(.72, 1.24), .49, 0)
		clip(choose("fs402204", "fs395265"), 17, 448, .76, .33, .17)
		grain("impactglass_light04", 91, 586, 97, 47, pick(.61, 1.11), .21, -.22)
	case "wood":
		clip(choose("wood01", "impactplank_medium02"), 0, 336, .83, .71, 0)
		clip(choose("fs109359", "fs183453"), 19, 795, pick(.92, .69), .73, -.16)
		clip(choose("fs183451", "fs183450"), 127, 417, 1.3, .39, .38)
		grain("impactwood_light05", 195, 434, 55, 23, .84, .19, -.3)
	case "stone":
		clip(choose("mining02", "fs418970"), 0, 664, .68, .73, 0)
		clip(choose("fs204110", "fs390858"), 61, 837, .76, .47, .13)
		grain("fs204110", 102, 1109, 134, 32, .56, .51, -.33)
		for i, t := range []float64{116, 193, 351, 640, 864} {
			clip(choose("mining04", "fs389692"), t, 189, .7+.42*jitter(), .53/(1+float64(i)), jitter())
		}
	case "glass":
		clip(choose("fs389804", "fs401619"), 0, 1050, pick(1.06, .92), .76, 0)
		clip(choose("fs203368", "fs245410"), 44, 810, 1.23, .29, -.29)
		grain("impactglass_light02", 179, 697, 62, 24, 1.23, .18, .52)
	case "metal":
		clip(choose("fs340566", "impactmetal_heavy04"), 0, 830, pick(.83, 1.13), .71, 0)
		clip(choose("fs164220", "fs326848"), 11, 738, .77, .46, .11)
		clip(choose("fs340534", "impacttin_medium02"), 136, 407, 1.04, .16, -.26)
	case "pot":
		clip(choose("fs214191", "fs214193"), 0, 285, .78, .66, 0)
		clip(choose("impactplate_heavy02", "fs401619"), 32, 622, .86, .74, .12)
		grain(choose("fs214190", "impactplate_light04"), 116, 534, 63, 28, 1.18, .32, -.31)
	case "grass", "gravel", "plank", "water", "snow":
		pairs := map[string][4]string{
			"grass":  {"footstep_grass01", "footstep_grass03", "fs395564", "fs411148"},
			"gravel": {"fs422758", "fs422747", "fs422743", "fs419931"},
			"plank":  {"fs405112", "fs405114", "footstep_wood02", "footstep_wood04"},
			"water":  {"fs391948", "fs391949", "fs398038", "fs398039"},
			"snow":   {"fs420552", "fs379212", "footstep_snow01", "footstep_snow04"},
		}
		sounds := pairs[id]
		for i := range 2 {
			t := float64(i) * pick(466, 354)
			pan := float64(2*i-1) * .16
			clip(choose(sounds[i], sounds[i+2]), t, 337, pick(.96, 1.07), .76, pan)
			clip(choose(sounds[i+2], sounds[i]), t+45, 216, 1.29, .26, pan)
			clip("impactsoft_medium03", t, 102, .76, .23, pan)
		}
	case "rain", "campfire":
		left, right := choose("fs137022", "fs380153"), choose("fs323427", "fs241195")
		if id == "campfire" {
			left, right = choose("fs363092", "fs150359"), choose("fs394754", "fs234550")
		}
		clip(left, 0, 2740, 1, .59, -.53)
		clip(right, 0, 2710, .965, .46, .56)
		grain(right, 0, 2530, 144, 22, 1.07, .18, .15)
	case "drop":
		clip(choose("fs269343", "fs95743"), 0, 569, pick(.83, 1.18), .67, 0)
		if alt {
			clip("fs269343", 226, 243, 1.37, .33, .18)
		}
	case "bird":
		clip(choose("fs182529", "fs234391"), 0, pick(710, 1450), 1, .65, -.12)
		if !alt {
			clip("fs182529", 731, 491, 1.12, .32, .37)
		}
	case "shot":
		clip(choose("fs427592", "fs427598"), 0, 1220, pick(1, .94), .88, 0)
		clip(choose("fs164220", "fs418970"), 5, 237, .84, .21, 0)
		clip("fs337233", pick(297, 460), 610, 1.16, .09, .43)
	case "reload":
		clip(choose("fs390620", "fs386203"), 0, 266, 1.08, .56, -.13)
		clip(choose("fs340534", "fs398412"), 275, 276, .81, .59, .13)
		clip(choose("fs386207", "fs390621"), pick(526, 634), 392, 1.32, .73, 0)
		clip("impactmetal_light02", pick(617, 783), 148, .63, .37, 0)
	case "shell":
		clip(choose("fs337233", "fs337235"), 0, 1250, pick(1.05, .88), .82, .12)
		if alt {
			clip("fs337236", 183, 716, 1.24, .29, -.39)
		}
	case "ricochet":
		clip(choose("fs267893", "fs267341"), 0, 590, 1.18, .71, -.26)
		clip(choose("fs395264", "fs394877"), 46, 437, 1.12, .36, .47)
	case "blast":
		clip(choose("fs367622", "fs401628"), 0, 2170, pick(.92, .73), .81, 0)
		clip(choose("fs401609", "fs418970"), 9, 630, .62, .56, 0)
		grain("fs204110", 235, 1060, 109, 23, .74, .16, -.41)
	}
	if mix < 1 {
		gain := (1 - mix) * .68
		if id == "bird" || id == "campfire" || id == "rain" || id == "shell" {
			gain *= .22
		}
		for _, v := range synth {
			v["ops"] = append(v["ops"].([]obj), obj{"gain": obj{"by": gain}})
			layers = append(layers, v)
		}
	}
	return layers
}
