import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Rig2d 汎用マルチレイヤーアセット＋リグ JSON 自動ビルドスクリプト
let brainDir = "/Users/abab/.gemini/antigravity/brain/10adc391-8f22-46e2-8582-d80add356bd0"
let outDir   = "/Users/abab/Desktop/flix_game_engine/examples/rig2d-demo/assets/chinatsu"

let srcTorso     = "\(brainDir)/chinatsu_layer_torso_1796940082437.jpg"
let srcArmsDown  = "\(brainDir)/chinatsu_layer_arms_v2_1796940103986.jpg"
let srcArmsChest = "\(brainDir)/chinatsu_layer_arms_chest_1796957053364.jpg"
let srcFaceSkin  = "\(brainDir)/chinatsu_layer_face_skin_1796956983003.jpg"
let srcHairFront = "\(brainDir)/chinatsu_layer_hair_front_1796957004546.jpg"
let srcHairBack  = "\(brainDir)/chinatsu_layer_hair_back_1796939705624.jpg"
let srcEyesHalf  = "\(brainDir)/chinatsu_eyes_half_src_1796956981593.jpg"

struct RGBA { let w: Int; let h: Int; var data: [UInt8] }

func loadRGBA(_ path: String) -> RGBA {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    let w = img.width, h = img.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    for i in stride(from: 0, to: buf.count, by: 4) {
        let a = buf[i+3]
        if a > 0 && a < 255 {
            buf[i+0] = UInt8(min(255, Int(buf[i+0]) * 255 / Int(a)))
            buf[i+1] = UInt8(min(255, Int(buf[i+1]) * 255 / Int(a)))
            buf[i+2] = UInt8(min(255, Int(buf[i+2]) * 255 / Int(a)))
        }
    }
    return RGBA(w: w, h: h, data: buf)
}

func savePNG(_ path: String, _ im: RGBA) {
    var pm = im.data
    for i in stride(from: 0, to: pm.count, by: 4) {
        let a = Int(pm[i+3])
        pm[i+0] = UInt8((Int(pm[i+0]) * a + 127) / 255)
        pm[i+1] = UInt8((Int(pm[i+1]) * a + 127) / 255)
        pm[i+2] = UInt8((Int(pm[i+2]) * a + 127) / 255)
    }
    let ctx = CGContext(data: &pm, width: im.w, height: im.h, bitsPerComponent: 8, bytesPerRow: im.w * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let cg = ctx.makeImage()!
    let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, cg, nil)
    CGImageDestinationFinalize(dst)
}

func removeWhiteBG(_ src: RGBA, clearInnerWhite: Bool = false) -> RGBA {
    let W = src.w, H = src.h
    var bg = [Bool](repeating: false, count: W * H)
    var q = [Int](); q.reserveCapacity(W * H / 2)
    func isWhite(_ idx: Int, _ thr: Int) -> Bool {
        let o = idx * 4
        let r = Int(src.data[o]), g = Int(src.data[o+1]), b = Int(src.data[o+2])
        let mx = max(r, max(g, b)), mn = min(r, min(g, b))
        return mn >= thr && (mx - mn) <= 18
    }
    for x in 0..<W {
        if isWhite(x, 232) { bg[x] = true; q.append(x) }
        let bi = (H - 1) * W + x
        if isWhite(bi, 232) { bg[bi] = true; q.append(bi) }
    }
    for y in 0..<H {
        let li = y * W
        if !bg[li] && isWhite(li, 232) { bg[li] = true; q.append(li) }
        let ri = y * W + (W - 1)
        if !bg[ri] && isWhite(ri, 232) { bg[ri] = true; q.append(ri) }
    }
    var head = 0
    while head < q.count {
        let idx = q[head]; head += 1
        let x = idx % W, y = idx / W
        let nbs = [x > 0 ? idx - 1 : -1, x + 1 < W ? idx + 1 : -1, y > 0 ? idx - W : -1, y + 1 < H ? idx + W : -1]
        for ni in nbs where ni >= 0 && !bg[ni] {
            if isWhite(ni, 234) { bg[ni] = true; q.append(ni) }
        }
    }
    if clearInnerWhite {
        // For front hair / clasped arms where enclosed pure-white holes exist between strands/sleeves
        for i in 0..<(W * H) {
            if !bg[i] && isWhite(i, 242) { bg[i] = true }
        }
    }
    var alphaF = [Float](repeating: 1.0, count: W * H)
    for i in 0..<(W * H) { if bg[i] { alphaF[i] = 0.0 } }
    for y in 1..<(H - 1) {
        for x in 1..<(W - 1) {
            let idx = y * W + x
            if !bg[idx] {
                if bg[idx-1] || bg[idx+1] || bg[idx-W] || bg[idx+W] {
                    let o = idx * 4
                    let lum = (Float(src.data[o]) + Float(src.data[o+1]) + Float(src.data[o+2])) / (3.0 * 255.0)
                    if lum > 0.65 { alphaF[idx] = max(0.0, min(1.0, (0.90 - lum) / 0.25)) }
                }
            }
        }
    }
    var out = src.data
    for i in 0..<(W * H) {
        out[i*4 + 3] = UInt8(min(255, max(0, Int(round(alphaF[i] * 255.0)))))
    }
    for _ in 0..<5 {
        let prev = out
        for y in 1..<(H - 1) {
            for x in 1..<(W - 1) {
                let idx = y * W + x
                if prev[idx*4 + 3] < 220 {
                    var sr = 0, sg = 0, sb = 0, cnt = 0
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let ni = (y + dy) * W + (x + dx)
                            if prev[ni*4 + 3] >= 220 {
                                sr += Int(prev[ni*4]); sg += Int(prev[ni*4+1]); sb += Int(prev[ni*4+2]); cnt += 1
                            }
                        }
                    }
                    if cnt > 0 {
                        out[idx*4+0] = UInt8(sr / cnt)
                        out[idx*4+1] = UInt8(sg / cnt)
                        out[idx*4+2] = UInt8(sb / cnt)
                    }
                }
            }
        }
    }
    return RGBA(w: W, h: H, data: out)
}

func extractEyePatch(_ srcPath: String, _ outName: String) {
    let im = loadRGBA(srcPath)
    let u0: Float = 0.37, u1: Float = 0.63, v0: Float = 0.165, v1: Float = 0.292
    let cx: Float = 0.50, cy: Float = 0.228, rx: Float = 0.108, ry: Float = 0.052
    let x0 = Int(floor(u0 * Float(im.w))), x1 = Int(ceil(u1 * Float(im.w)))
    let y0 = Int(floor(v0 * Float(im.h))), y1 = Int(ceil(v1 * Float(im.h)))
    let pw = x1 - x0, ph = y1 - y0
    var out = [UInt8](repeating: 0, count: pw * ph * 4)
    for py in 0..<ph {
        let sy = y0 + py
        let v = Float(sy) / Float(im.h)
        for px in 0..<pw {
            let sx = x0 + px
            let u = Float(sx) / Float(im.w)
            let d = hypot((u - cx) / rx, (v - cy) / ry)
            let m = min(1.0, max(0.0, (1.0 - d) / 0.22))
            let a = m * m * (3.0 - 2.0 * m)
            let si = (sy * im.w + sx) * 4, di = (py * pw + px) * 4
            out[di+0] = im.data[si+0]; out[di+1] = im.data[si+1]; out[di+2] = im.data[si+2]
            out[di+3] = UInt8(min(255, max(0, Int(round(a * 255.0)))))
        }
    }
    savePNG("\(outDir)/\(outName).png", RGBA(w: pw, h: ph, data: out))
    print("Saved \(outName).png (\(pw)x\(ph))")
}

let torsoIm     = removeWhiteBG(loadRGBA(srcTorso))
let armsDownAll = removeWhiteBG(loadRGBA(srcArmsDown))
let armsChestIm = removeWhiteBG(loadRGBA(srcArmsChest), clearInnerWhite: true)
let faceSkinIm  = removeWhiteBG(loadRGBA(srcFaceSkin))
let hairFrontIm = removeWhiteBG(loadRGBA(srcHairFront), clearInnerWhite: true)
let hairAll     = removeWhiteBG(loadRGBA(srcHairBack), clearInnerWhite: true)
let W = torsoIm.w, H = torsoIm.h

// Split armsDown into arm_l / arm_r
var armLIm = armsDownAll, armRIm = armsDownAll
for y in 0..<H {
    for x in 0..<W {
        let idx = (y * W + x) * 4
        if x >= W / 2 { armLIm.data[idx + 3] = 0 } else { armRIm.data[idx + 3] = 0 }
    }
}

// Split hairAll into hair_back / ponytail
var hairBackIm = hairAll, ponyIm = hairAll
for y in 0..<H {
    let v = Float(y) / Float(H)
    for x in 0..<W {
        let u = Float(x) / Float(W)
        let idx = (y * W + x) * 4
        let isPony = (u > 0.565 && v > 0.285) || (u > 0.54 && v > 0.33)
        if isPony { hairBackIm.data[idx + 3] = 0 } else { ponyIm.data[idx + 3] = 0 }
    }
}

savePNG("\(outDir)/layer_torso.png",      torsoIm)
savePNG("\(outDir)/layer_arm_l.png",      armLIm)
savePNG("\(outDir)/layer_arm_r.png",      armRIm)
savePNG("\(outDir)/layer_arms_chest.png", armsChestIm)
savePNG("\(outDir)/layer_face_skin.png",  faceSkinIm)
savePNG("\(outDir)/layer_hair_front.png", hairFrontIm)
savePNG("\(outDir)/layer_hair_back.png",  hairBackIm)
savePNG("\(outDir)/layer_ponytail.png",   ponyIm)
extractEyePatch(srcEyesHalf, "eyes_half")

// Composite side-by-side preview: Pose A (down arms) vs Pose B (chest clasped arms + front hair!)
func composite(_ layers: [RGBA]) -> RGBA {
    var out = [UInt8](repeating: 240, count: W * H * 4)
    for i in stride(from: 0, to: out.count, by: 4) { out[i]=240; out[i+1]=235; out[i+2]=228; out[i+3]=255 }
    for im in layers {
        for i in 0..<(W * H) {
            let si = i * 4
            let a = Float(im.data[si+3]) / 255.0
            if a <= 0.001 { continue }
            for c in 0..<3 {
                out[si+c] = UInt8(min(255, max(0, Int(round(Float(im.data[si+c]) * a + Float(out[si+c]) * (1.0 - a))))))
            }
        }
    }
    return RGBA(w: W, h: H, data: out)
}
let pA = composite([hairBackIm, armLIm, armRIm, torsoIm, ponyIm, faceSkinIm, hairFrontIm])
let pB = composite([hairBackIm, torsoIm, ponyIm, armsChestIm, faceSkinIm, hairFrontIm])
var side = [UInt8](repeating: 255, count: (W * 2) * H * 4)
for y in 0..<H {
    for x in 0..<W {
        for c in 0..<4 {
            side[(y * W * 2 + x) * 4 + c] = pA.data[(y * W + x) * 4 + c]
            side[(y * W * 2 + W + x) * 4 + c] = pB.data[(y * W + x) * 4 + c]
        }
    }
}
savePNG("\(brainDir)/scratch/rig90_preview.png", RGBA(w: W * 2, h: H, data: side))
print("Saved scratch/rig90_preview.png")

// Build 10-layer 90%+ quality Rig2d JSON!
let aspect = Float(W) / Float(H)
struct BoneDef { let name: String; let parent: Int; let x: Float; let y: Float }
let bones: [BoneDef] = [
    BoneDef(name: "root",      parent: -1, x: 0.50, y: 0.98), // 0
    BoneDef(name: "pelvis",    parent: 0,  x: 0.50, y: 0.72), // 1
    BoneDef(name: "chest",     parent: 1,  x: 0.50, y: 0.58), // 2
    BoneDef(name: "head",      parent: 2,  x: 0.50, y: 0.33), // 3
    BoneDef(name: "hairBack",  parent: 3,  x: 0.50, y: 0.24), // 4
    BoneDef(name: "pony1",     parent: 3,  x: 0.60, y: 0.30), // 5
    BoneDef(name: "pony2",     parent: 5,  x: 0.64, y: 0.40), // 6
    BoneDef(name: "armL",      parent: 2,  x: 0.34, y: 0.405), // 7
    BoneDef(name: "forearmL",  parent: 7,  x: 0.30, y: 0.595), // 8
    BoneDef(name: "armR",      parent: 2,  x: 0.66, y: 0.405), // 9
    BoneDef(name: "forearmR",  parent: 9,  x: 0.70, y: 0.595), // 10
    BoneDef(name: "skirtL",    parent: 1,  x: 0.38, y: 0.74), // 11
    BoneDef(name: "skirtR",    parent: 1,  x: 0.62, y: 0.74), // 12
    BoneDef(name: "eyeballs",  parent: 3,  x: 0.50, y: 0.23), // 13
    BoneDef(name: "hairFront", parent: 3,  x: 0.50, y: 0.11), // 14 (independent front bangs & side locks sway!)
    BoneDef(name: "armsChest", parent: 2,  x: 0.50, y: 0.48)  // 15 (Arm Pose B breathing/gesture bounce!)
]

func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)
}

func buildGridPart(
    name: String, slot: String, variant: String, tex: String,
    im: RGBA, gxN: Int, gyN: Int,
    weightFn: (Float, Float) -> (Int, Float, Int, Float, Int, Float)
) -> String {
    var active = [Bool](repeating: false, count: gxN * gyN)
    for gy in 0..<gyN {
        let y0 = gy * H / gyN, y1 = min(H, (gy + 1) * H / gyN)
        for gx in 0..<gxN {
            let x0 = gx * W / gxN, x1 = min(W, (gx + 1) * W / gxN)
            var hit = false
            outer: for y in stride(from: y0, to: y1, by: 2) {
                for x in stride(from: x0, to: x1, by: 2) {
                    if im.data[(y * W + x) * 4 + 3] > 12 { hit = true; break outer }
                }
            }
            active[gy * gxN + gx] = hit
        }
    }
    var vMap = [Int](repeating: -1, count: (gxN + 1) * (gyN + 1))
    var verts: [(Float, Float, Float, Float, Int, Float, Int, Float, Int, Float)] = []
    func getV(_ vx: Int, _ vy: Int) -> Int {
        let key = vy * (gxN + 1) + vx
        if vMap[key] >= 0 { return vMap[key] }
        let u = Float(vx) / Float(gxN), v = Float(vy) / Float(gyN)
        let (b0, w0, b1, w1, b2, w2) = weightFn(u, v)
        let idx = verts.count
        verts.append((u, v, u, v, b0, w0, b1, w1, b2, w2))
        vMap[key] = idx
        return idx
    }
    var tris: [Int] = []
    for gy in 0..<gyN {
        for gx in 0..<gxN {
            if !active[gy * gxN + gx] { continue }
            let i00 = getV(gx, gy), i10 = getV(gx+1, gy), i01 = getV(gx, gy+1), i11 = getV(gx+1, gy+1)
            tris.append(contentsOf: [i00, i10, i11, i00, i11, i01])
        }
    }
    var s = "    {\n      \"name\": \"\(name)\", \"slot\": \"\(slot)\", \"variant\": \"\(variant)\",\n"
    s += "      \"fillTex\": \"\(tex)\", \"rimTex\": \"\(tex)\",\n      \"verts\": [\n"
    for (i, v) in verts.enumerated() {
        let c = i + 1 < verts.count ? "," : ""
        s += "        [\(String(format: "%.4f", v.0)),\(String(format: "%.4f", v.1)),\(String(format: "%.4f", v.2)),\(String(format: "%.4f", v.3)),\(v.4),\(String(format: "%.3f", v.5)),\(v.6),\(String(format: "%.3f", v.7)),\(v.8),\(String(format: "%.3f", v.9))]\(c)\n"
    }
    s += "      ],\n      \"tris\": [" + tris.map(String.init).joined(separator: ",") + "]\n    }"
    return s
}

func subGridPartJson(_ name: String, _ slot: String, _ variant: String, _ tex: String,
                     _ u0: Float, _ v0: Float, _ u1: Float, _ v1: Float, _ bone: Int) -> String {
    let nx = 6, ny = 4
    var verts: [(Float, Float, Float, Float)] = []
    for iy in 0...ny {
        let ty = Float(iy) / Float(ny), ry = v0 + (v1 - v0) * ty
        for ix in 0...nx {
            let tx = Float(ix) / Float(nx), rx = u0 + (u1 - u0) * tx
            verts.append((rx, ry, tx, ty))
        }
    }
    var tris: [Int] = []
    for iy in 0..<ny {
        for ix in 0..<nx {
            let i00 = iy * (nx + 1) + ix, i10 = i00 + 1, i01 = i00 + (nx + 1), i11 = i01 + 1
            tris.append(contentsOf: [i00, i10, i11, i00, i11, i01])
        }
    }
    var s = "    {\n      \"name\": \"\(name)\", \"slot\": \"\(slot)\", \"variant\": \"\(variant)\",\n"
    s += "      \"fillTex\": \"\(tex)\", \"rimTex\": \"\(tex)\",\n      \"verts\": [\n"
    for (i, q) in verts.enumerated() {
        let c = i + 1 < verts.count ? "," : ""
        s += "        [\(String(format: "%.4f", q.0)),\(String(format: "%.4f", q.1)),\(String(format: "%.3f", q.2)),\(String(format: "%.3f", q.3)),\(bone),1.0,\(bone),0.0,\(bone),0.0]\(c)\n"
    }
    s += "      ],\n      \"tris\": [" + tris.map(String.init).joined(separator: ",") + "]\n    }"
    return s
}

var parts: [String] = []
// 1) Back hair
parts.append(buildGridPart(name: "hair_back", slot: "base", variant: "default", tex: "chinatsu_hair_back",
                           im: hairBackIm, gxN: 12, gyN: 16) { _, _ in (4, 1.0, 4, 0.0, 4, 0.0) })
// 2) Arm Pose A (down arms, slot="arms", variant="down")
parts.append(buildGridPart(name: "arm_l", slot: "arms", variant: "down", tex: "chinatsu_arm_l",
                           im: armLIm, gxN: 14, gyN: 22) { _, v in
    let t = smoothstep(0.55, 0.65, v); return (7, 1.0 - t, 8, t, 7, 0.0)
})
parts.append(buildGridPart(name: "arm_r", slot: "arms", variant: "down", tex: "chinatsu_arm_r",
                           im: armRIm, gxN: 14, gyN: 22) { _, v in
    let t = smoothstep(0.55, 0.65, v); return (9, 1.0 - t, 10, t, 9, 0.0)
})
// 3) Torso
parts.append(buildGridPart(name: "torso", slot: "base", variant: "default", tex: "chinatsu_torso",
                           im: torsoIm, gxN: 18, gyN: 26) { u, v in
    var w = [Float](repeating: 0.0, count: 16)
    if v <= 0.48 { w[2] = 1.0 }
    else if v <= 0.70 { let t = smoothstep(0.48, 0.70, v); w[2] = 1.0 - t; w[1] = t }
    else { let t = smoothstep(0.70, 0.96, v); w[1] = 1.0 - t; w[0] = t }
    let skDown = smoothstep(0.74, 0.90, v)
    let skL = skDown * smoothstep(0.46, 0.24, u) * 0.55
    let skR = skDown * smoothstep(0.54, 0.76, u) * 0.55
    if skL > 0.001 { let k = 1.0 - skL; for i in 0..<16 { w[i] *= k }; w[11] += skL }
    if skR > 0.001 { let k = 1.0 - skR; for i in 0..<16 { w[i] *= k }; w[12] += skR }
    var sc: [(Int, Float)] = []
    for i in 0..<16 where w[i] > 0.0001 { sc.append((i, w[i])) }
    sc.sort { $0.1 > $1.1 }
    let top = Array(sc.prefix(3))
    let sum = top.reduce(Float(0.0)) { $0 + $1.1 }
    return (top[0].0, top[0].1 / sum,
            top.count > 1 ? top[1].0 : top[0].0, top.count > 1 ? top[1].1 / sum : 0.0,
            top.count > 2 ? top[2].0 : top[0].0, top.count > 2 ? top[2].1 / sum : 0.0)
})
// 4) Arm Pose B (hands gently clasped in front of chest, slot="arms", variant="chest" — behind ponytail so hair flows over shoulder!)
parts.append(buildGridPart(name: "arms_chest", slot: "arms", variant: "chest", tex: "chinatsu_arms_chest",
                           im: armsChestIm, gxN: 16, gyN: 18) { _, v in
    // Top shoulder stays pinned to chest(2), elbows & clasped hands follow armsChest(15)!
    let t = smoothstep(0.42, 0.52, v); return (2, 1.0 - t, 15, t, 2, 0.0)
})
// 5) Independent Side Ponytail (flows cleanly in front of both Arm Pose A and Arm Pose B shoulders!)
parts.append(buildGridPart(name: "ponytail", slot: "base", variant: "default", tex: "chinatsu_ponytail",
                           im: ponyIm, gxN: 12, gyN: 16) { _, v in
    let t = smoothstep(0.32, 0.44, v); return (5, 1.0 - t, 6, t, 5, 0.0)
})
// 6) Face Skin (hairless forehead + face + ears)
parts.append(buildGridPart(name: "head", slot: "base", variant: "default", tex: "chinatsu_face_skin",
                           im: faceSkinIm, gxN: 16, gyN: 18) { _, _ in (3, 1.0, 3, 0.0, 3, 0.0) })
// 7) Eyes (3-layer gaze tracking for "open" + "half" mid-blink + expressions!)
parts.append(subGridPartJson("eyes_open_sclera", "eyes", "open", "chinatsu_eyes_open_sclera", 0.37, 0.165, 0.63, 0.292, 3))
parts.append(subGridPartJson("eyes_open_pupils", "eyes", "open", "chinatsu_eyes_open_pupils", 0.37, 0.165, 0.63, 0.292, 13))
parts.append(subGridPartJson("eyes_open_frame",  "eyes", "open", "chinatsu_eyes_open_frame",  0.37, 0.165, 0.63, 0.292, 3))
let eyeVars = [("half","chinatsu_eyes_half"),("closed","chinatsu_eyes_closed"),("smile","chinatsu_eyes_smile"),("wide","chinatsu_eyes_wide"),("think","chinatsu_eyes_think")]
for (v, t) in eyeVars { parts.append(subGridPartJson("eyes_\(v)", "eyes", v, t, 0.37, 0.165, 0.63, 0.292, 3)) }
// 8) Mouth (crossfade-ready!)
let mouthVars = [("closed","chinatsu_mouth_closed"),("talk","chinatsu_mouth_talk"),("smile","chinatsu_mouth_smile"),("surprise","chinatsu_mouth_surprise"),("think","chinatsu_mouth_think")]
for (v, t) in mouthVars { parts.append(subGridPartJson("mouth_\(v)", "mouth", v, t, 0.43, 0.268, 0.57, 0.330, 3)) }
// 9) Independent Front Hair & Side Locks (in front of eyes/brows! Top pinned to head(3), tips sway with hairFront(14)!)
parts.append(buildGridPart(name: "hair_front", slot: "base", variant: "default", tex: "chinatsu_hair_front",
                           im: hairFrontIm, gxN: 16, gyN: 18) { _, v in
    let t = smoothstep(0.14, 0.30, v); return (3, 1.0 - t, 14, t, 3, 0.0)
})

var json = "{\n  \"aspect\": \(String(format: "%.4f", aspect)),\n  \"bones\": [\n"
for (i, b) in bones.enumerated() {
    let c = i + 1 < bones.count ? "," : ""
    json += "    {\"name\": \"\(b.name)\", \"parent\": \(b.parent), \"x\": \(String(format: "%.4f", b.x)), \"y\": \(String(format: "%.4f", b.y))}\(c)\n"
}
json += "  ],\n  \"parts\": [\n" + parts.joined(separator: ",\n") + "\n  ]\n}\n"
try! json.write(toFile: "\(outDir)/rig_chinatsu.json", atomically: true, encoding: .utf8)
print("Wrote 10-layer 90%+ rig_chinatsu.json!")
