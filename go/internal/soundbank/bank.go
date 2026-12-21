// Package soundbank provides reproducible sound designs for the snd renderer.
package soundbank

type Preset struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	Group string `json:"group"`
}

var Catalog = []Preset{
	{"coin", "コイン", "報酬"}, {"treasure", "宝箱", "報酬"}, {"level_up", "レベルアップ", "報酬"}, {"gem", "宝石", "報酬"}, {"quest", "クエスト達成", "報酬"},
	{"confirm", "決定", "UI"}, {"cancel", "キャンセル", "UI"}, {"cursor", "カーソル移動", "UI"}, {"error", "エラー", "UI"}, {"notify", "通知", "UI"},
	{"jump", "ジャンプ", "移動"}, {"land", "着地", "移動"}, {"dash", "ダッシュ", "移動"}, {"bounce", "バネ", "移動"}, {"fly", "滑空", "移動"},
	{"sword", "剣の一閃", "戦闘"}, {"punch", "パンチ", "戦闘"}, {"guard", "ガード", "戦闘"}, {"crit", "クリティカル", "戦闘"}, {"bow", "弓矢", "戦闘"},
	{"heal", "回復", "魔法"}, {"fire", "火球", "魔法"}, {"ice", "氷結", "魔法"}, {"thunder", "落雷", "魔法"}, {"summon", "召喚", "魔法"},
	{"laser", "レーザー", "SF"}, {"warp", "ワープ", "SF"}, {"shield", "シールド", "SF"}, {"charge", "チャージ", "SF"}, {"robot", "ロボットの声", "SF"},
	{"wood", "木箱の破壊", "物理"}, {"stone", "岩の崩落", "物理"}, {"glass", "ガラスの破片", "物理"}, {"metal", "金属の衝突", "物理"}, {"pot", "壺の破損", "物理"},
	{"grass", "草地", "足音"}, {"gravel", "砂利", "足音"}, {"plank", "板張り", "足音"}, {"water", "水たまり", "足音"}, {"snow", "雪道", "足音"},
	{"rain", "雨", "環境"}, {"wind", "風", "環境"}, {"campfire", "焚き火", "環境"}, {"drop", "水滴", "環境"}, {"bird", "小鳥", "環境"},
	{"shot", "銃声", "武器"}, {"reload", "リロード", "武器"}, {"shell", "薬莢", "武器"}, {"ricochet", "跳弾", "武器"}, {"blast", "爆発", "武器"},
}

type obj = map[string]any

// Voices returns independent layers. Each recipe holds the same musical role
// across takes so that editing the pitch still preserves the intervals.
func Voices(id, side string, seed int, pitch, brightness, duration float64) []map[string]any {
	var voices []obj
	alt := side == "B"
	pick := func(a, b float64) float64 {
		if alt {
			return b
		}
		return a
	}
	choose := func(a, b string) string {
		if alt {
			return b
		}
		return a
	}
	state := uint32(seed) * 0x9e3779b9
	random := func() float64 { state = 1664525*state + 1013904223; return float64(state>>8) / 16777216 }
	pitch *= .964 + .072*random()
	duration *= .96 + .08*random()
	tint := .38 + 1.24*brightness
	add := func(at, pan, ms, attack float64, src obj, fx ...obj) {
		ops := append([]obj{src}, fx...)
		ops = append(ops, obj{"adsr": obj{"attack_ms": attack * duration, "decay_ms": ms * .36 * duration, "sustain": .28, "release_ms": ms * .31 * duration}})
		voices = append(voices, obj{"at": at * duration, "pan": pan, "ops": ops})
	}
	tone := func(w string, at, h, end, ms, amp, attack, pan float64) {
		p := obj{"wave": w, "hz": h * pitch, "to_hz": end * pitch, "ms": ms * duration, "amp": amp}
		if w == "fm" {
			p["ratio"] = pick(2, 1.414)
			p["index"] = .65 * tint
		}
		add(at, pan, ms, attack, obj{"osc": p}, obj{"lowpass": obj{"hz": (1100 + 2*h) * tint, "stages": 2}})
	}
	sweep := func(at, h, end, ms, amp float64) { tone(choose("sine", "triangle"), at, h, end, ms, amp, 2, 0) }
	hit := func(mat string, at, h, ms, amp float64) {
		add(at, (random()-.5)*.48, ms, .6, obj{"modal": obj{"material": mat, "hz": h * pitch, "ms": ms * duration, "amp": amp}}, obj{"lowpass": obj{"hz": 5000 * tint, "stages": 1}})
	}
	air := func(at, h, end, ms, amp, attack float64) {
		add(at, (random()-.5)*.36, ms, attack, obj{"colored": obj{"kind": choose("pink", "white"), "seed": 1 + int(random()*9998), "ms": ms * duration, "amp": amp}}, obj{"svf": obj{"hz": h * tint * pitch, "to_hz": end * tint * pitch, "q": pick(.7, .44), "gain": 1}})
	}
	notes := func(at, step, ms float64, seq ...float64) {
		for i, h := range seq {
			t := at + step*float64(i)*pick(1, .87)
			pan := .22 * float64(2*(i%2)-1)
			tone(choose("sine", "fm"), t, h, h, ms*pick(1, 1.35), .22, 4, pan)
			tone("sine", t+2, h*pick(2.002, 1.502), h*pick(2, 1.5), ms*.54, .046*tint, 2, -pan)
		}
	}
	switch id {
	case "coin":
		notes(0, 72, 225, 988, 1319)
	case "treasure":
		hit("wood", 0, 180, 240, .26)
		hit("steel", 82, 740, 270, .12)
		notes(140, 60, 480, 523, 659, 784, 1047, 1319)
	case "level_up":
		notes(0, 92, 360, 392, 494, 587, 784, 988, 1175, 1568)
		sweep(544, 392, 392, 520, .13)
	case "gem":
		hit("glass", 0, 1210, 510, .14)
		notes(24, 52, 370, 880, 1319, 1760)
	case "quest":
		notes(0, 146, 450, 330, 392, 523, 659)
		notes(427, 14, 610, 262, 392, 784)
	case "confirm":
		notes(0, 52, 168, 523, 784)
	case "cancel":
		notes(0, 62, 141, 466, 311)
	case "cursor":
		sweep(0, 822, 531, 56, .22)
		hit(choose("wood", "rubber"), 0, 380, 73, .2)
	case "error":
		for _, t := range []float64{0, 150} {
			tone(choose("triangle", "saw"), t, 195, 142, 127, .14, 4, 0)
			sweep(t, 233, 174, 122, .12)
		}
	case "notify":
		notes(0, 128, 414, 659, 988, 880)
	case "jump":
		sweep(0, 193, pick(740, 988), 231, .23)
		sweep(7, 386, 1420, 124, .055*tint)
	case "land":
		air(0, 750, 210, 205, .49, 1)
		hit(choose("rubber", "wood"), 4, 120, 172, .19)
		sweep(0, 133, 53, 148, .17)
	case "dash":
		air(0, 4400, 390, 242, .63, 49)
		sweep(35, 329, 70, 163, .064)
	case "bounce":
		hit("rubber", 0, 122, 245, .19)
		sweep(6, 141, 668, 140, .2)
		sweep(136, 668, 289, 176, .136)
	case "fly":
		air(0, 320, 1890, 720, .43, 207)
		air(354, 2100, 310, 770, .29, 180)
	case "sword":
		air(0, 690, 5200, 148, .61, 51)
		air(84, 4200, 410, 248, .37, 15)
		hit(choose("steel", "glass"), 103, 1003, 409, .095)
	case "punch":
		air(0, 1700, 182, 136, .57, 1)
		sweep(0, 213, 49, 132, .3)
		hit(choose("wood", "rubber"), 3, 162, 94, .13)
	case "guard":
		hit("steel", 0, pick(421, 302), 546, .29)
		hit("steel", 9, 780, 350, .17)
		air(0, 3800, 763, 85, .46, 1)
	case "crit":
		air(0, 5600, 350, 178, .68, 1)
		hit("steel", 9, 779, 489, .23)
		sweep(13, 310, 52, 331, .28)
		notes(54, 29, 275, 1175, 1568)
	case "bow":
		tone(choose("triangle", "fm"), 0, 286, 168, 236, .18, 1, 0)
		air(12, 3170, 710, 374, .44, 23)
		hit("wood", 0, 792, 72, .14)
	case "heal":
		notes(0, 92, 750, 523, 659, 784, 988, 1175, 1568)
		tone("sine", 0, 262, 262, 1340, .115, 230, 0)
	case "fire":
		air(0, 122, 1550, 433, .62, 105)
		air(251, 1130, 120, 699, .53, 34)
		sweep(220, 155, 48, 443, .124)
	case "ice":
		for i := 0; i < 9; i++ {
			hit(choose("glass", "ceramic"), float64(i*i)*6, 700+float64(i)*119, 448, .15)
		}
		air(0, 2000, 5210, 614, .18, 185)
	case "thunder", "blast", "shot":
		span := map[string]float64{"thunder": 1900, "blast": 974, "shot": 413}[id]
		air(0, 5500, 213, span*.24, .78, 1)
		sweep(0, pick(169, 236), 44, span*.38, .21)
		for i := 0; i < 6; i++ {
			air(float64(i)*span*.085, 120+random()*390, 64, span*.56, .69/(1+float64(i)*.26), 8)
		}
		if id == "shot" {
			hit("steel", 20, 588, 194, .09)
		}
	case "summon":
		tone(choose("triangle", "fm"), 0, 98, 196, 1490, .18, 312, 0)
		notes(320, 108, 870, 294, 349, 440, 587, 698, 880, 1175)
	case "laser":
		tone(choose("square", "fm"), 0, 1490, 94, 258, .18, 2, 0)
		sweep(26, 790, 65, 268, .12)
	case "warp":
		for i := 0; i < 5; i++ {
			tone(choose("saw", "fm"), float64(i)*51, 139+float64(i)*15, 1600, 714, .061, 133, float64(i-2)*.18)
		}
	case "shield":
		hit(choose("glass", "steel"), 0, 376, 771, .19)
		tone("fm", 0, 177, 531, 682, .117, 116, 0)
	case "charge":
		tone(choose("triangle", "saw"), 0, 92, 826, 1140, .158, 416, 0)
		sweep(143, 181, 1652, 983, .1)
		notes(941, 38, 216, 826, 1652)
	case "robot":
		for i, h := range []float64{336, 567, 380, 610, 411} {
			tone(choose("fm", "square"), float64(i)*96, h, h*1.22, 84, .14, 3, 0)
		}
	case "wood", "stone", "glass", "metal", "pot":
		mat := map[string]string{"metal": "steel", "pot": "ceramic", "wood": "wood", "stone": "stone", "glass": "glass"}[id]
		h := map[string]float64{"wood": 188, "stone": 106, "glass": 1030, "metal": 362, "pot": 489}[id] * pick(1, .74)
		hit(mat, 0, h, 490, .31)
		air(0, 4*h, h, 168, .37, 1)
		for i := 1; i <= 8; i++ {
			hit(mat, float64(i*i)*pick(7, 11), h*(1.3+random()*1.8), 156+random()*256, .24/(1+.43*float64(i)))
		}
	case "grass", "gravel", "plank", "water", "snow":
		for i := 0; i < 2; i++ {
			t := float64(i) * pick(466, 354)
			sweep(t, 129, 62, 114, .094)
			air(t, 461, 144, 187, .39, 11)
			switch id {
			case "plank":
				hit("wood", t, 174+random()*55, 229, .25)
				hit("wood", t+79, 313, 102, .11)
			case "water":
				air(t+27, 630, 3180, 232, .4, 12)
				for j := 0; j < 4; j++ {
					sweep(t+42+random()*138, 334+random()*536, 1287, 65, .045)
				}
			case "grass":
				air(t+16, 3150, 1200, 299, .4, 39)
			case "snow":
				air(t+16, 1340, 4100, 303, .27, 66)
				air(t+52, 880, 377, 246, .29, 23)
			case "gravel":
				for j := 0; j < 7; j++ {
					hit("stone", t+random()*154, 460+random()*643, 49, .079)
				}
			}
		}
	case "rain", "campfire":
		air(0, 1000, 870, 2280, .31, 170)
		for i := 0; i < 37; i++ {
			t := random() * 1890
			h := 940 + random()*3800
			if id == "rain" {
				air(t, h, h*.75, 38+random()*70, .16, 2)
			} else {
				hit("wood", t, h*.39, 24+random()*50, .021+random()*.068)
			}
		}
		if id == "campfire" {
			air(0, 183, 241, 2210, .64, 119)
		}
	case "wind":
		air(0, 169, 775, 1796, .58, 620)
		air(738, 640, 156, 1630, .4, 384)
		tone("sine", 439, 296, 431, 1325, .023, 317, 0)
	case "drop":
		sweep(0, 473, 1037, 137, .19)
		sweep(138, 712, 1300, 79, .054)
		air(0, 1640, 381, 72, .15, 1)
	case "bird":
		for i := 0; i < 3; i++ {
			t := float64(i) * 213
			h := 1580 + random()*350
			sweep(t, h, 2910, 93, .102)
			sweep(t+91, 2910, h*1.16, 55, .08)
		}
	case "reload":
		for i, t := range []float64{0, 96, 410, 467} {
			hit("steel", t, 286+float64(i)*107, 125, .15)
			air(t, 2790, 360, 86, .47, 1)
		}
		air(223, 330, 1824, 185, .293, 21)
	case "shell":
		for i, t := range []float64{0, 235, 374, 451, 492} {
			hit("steel", t, pick(1040, 740)+random()*293, pick(203, 320), .25/(1+float64(i)))
		}
	case "ricochet":
		hit("steel", 0, 1010, 118, .23)
		tone(choose("sine", "fm"), 29, 2230, 413, 445, .16, 9, .41)
		air(12, 3730, 645, 276, .25, 7)
	}
	return voices
}
