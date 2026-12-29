// DanYokeExt/Detector.swift — 弾の検出と回避方向の計算
import CoreGraphics
import CoreMedia
import CoreVideo

struct DodgeConfig {
    var bulletHues: [Double] = [0.0, 0.08, 0.14, 0.22, 0.33, 0.5, 0.62, 0.75, 0.86]
    var hueTolerance: Double = 0.07
    var minRadius: CGFloat = 6
    var maxRadius: CGFloat = 60
    var dangerRange: CGFloat = 0.28
    var dodgeStrength: CGFloat = 0.85
    var crowdWeight: CGFloat = 0.6
    var roundness: CGFloat = 0.55
    var selfHue: Double = 0.36
    var selfHueTolerance: Double = 0.06
    var selfMinSaturation: Double = 0.35
    var selfMaxArea: CGFloat = 0.004
}

struct Bullet {
    var position: CGPoint
    var velocity: CGPoint
    var radius: CGFloat
    var age: Double
    var hue: Double
}

struct SelfMarker {
    var position: CGPoint
    var found: Bool
}

final class BulletDetector {
    private var tracked: [Bullet] = []
    private let config: DodgeConfig
    init(config: DodgeConfig) { self.config = config }

    func detect(pixelBuffer: CVPixelBuffer, timestamp: CMTime) -> [Bullet] {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return [] }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        let step = 2
        var mask = [Bool](repeating: false, count: w * h)
        var ys = 0
        while ys < h {
            var xs = 0
            while xs < w {
                let i = ys * bytesPerRow + xs * 4
                let hue = hueOf(r: Int(ptr[i + 2]), g: Int(ptr[i + 1]), b: Int(ptr[i]))
                if config.bulletHues.contains(where: { abs(hue - $0) < config.hueTolerance }) {
                    mask[ys * w + xs] = true
                }
                xs += step
            }
            ys += step
        }

        var blobs: [(center: CGPoint, radius: CGFloat, hue: Double, round: CGFloat)] = []
        var visited = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        for y in stride(from: 0, to: h, by: step) {
            for x in stride(from: 0, to: w, by: step) {
                let idx = y * w + x
                if !mask[idx] || visited[idx] { continue }
                stack.removeAll(); stack.append(idx); visited[idx] = true
                var sx = 0, sy = 0, n = 0, hueSum = 0.0
                var minX = x, maxX = x, minY = y, maxY = y
                while let cur = stack.popLast() {
                    let cy = cur / w, cx = cur % w
                    sx += cx; sy += cy; n += 1
                    minX = min(minX, cx); maxX = max(maxX, cx)
                    minY = min(minY, cy); maxY = max(maxY, cy)
                    let i = cy * bytesPerRow + cx * 4
                    hueSum += hueOf(r: Int(ptr[i + 2]), g: Int(ptr[i + 1]), b: Int(ptr[i]))
                    for d in [-w, w, -1, 1] {
                        let nb = cur + d
                        if nb >= 0 && nb < mask.count && mask[nb] && !visited[nb] {
                            visited[nb] = true; stack.append(nb)
                        }
                    }
                }
                guard n >= 4 else { continue }
                let cx = CGFloat(sx) / CGFloat(n), cy = CGFloat(sy) / CGFloat(n)
                let radius = CGFloat(sqrt(Double(n))) * CGFloat(step) * 0.9
                guard radius >= config.minRadius, radius <= config.maxRadius else { continue }
                let bw = CGFloat(maxX - minX + 1), bh = CGFloat(maxY - minY + 1)
                let round = CGFloat(n) * CGFloat(step * step) / max(bw * bh, 1)
                guard round >= config.roundness else { continue }
                blobs.append((CGPoint(x: cx / CGFloat(w), y: cy / CGFloat(h)), radius, hueSum / Double(n), round))
            }
        }

        var next: [Bullet] = []
        for blob in blobs {
            var best: Bullet?; var bestDist: CGFloat = .infinity
            for old in tracked {
                let d = hypot(old.position.x - blob.center.x, old.position.y - blob.center.y)
                if d < bestDist { bestDist = d; best = old }
            }
            if let old = best, bestDist < 0.12 {
                var b = old
                let dt = max(timestamp.seconds - old.age, 1.0 / 60.0)
                b.velocity = CGPoint(x: (blob.center.x - old.position.x) / dt,
                                     y: (blob.center.y - old.position.y) / dt)
                b.position = blob.center; b.radius = blob.radius
                b.age = timestamp.seconds; b.hue = blob.hue
                next.append(b)
            } else {
                next.append(Bullet(position: blob.center, velocity: .zero,
                                   radius: blob.radius, age: timestamp.seconds, hue: blob.hue))
            }
        }
        tracked = next
        return next
    }

    func findSelf(pixelBuffer: CVPixelBuffer) -> SelfMarker {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return SelfMarker(position: CGPoint(x: 0.5, y: 0.5), found: false)
        }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let ptr = base.assumingMemoryBound(to: UInt8.self)
        let step = 2
        var sx = 0, sy = 0, n = 0
        var minX = w, maxX = 0, minY = h, maxY = 0
        var y = 0
        while y < h {
            var x = 0
            while x < w {
                let i = y * bytesPerRow + x * 4
                let r = Int(ptr[i + 2]), g = Int(ptr[i + 1]), b = Int(ptr[i])
                let hue = hueOf(r: r, g: g, b: b)
                let mx = max(r, g, b), mn = min(r, g, b)
                let sat = mx == 0 ? 0 : Double(mx - mn) / Double(mx)
                if abs(hue - config.selfHue) < config.selfHueTolerance, sat >= config.selfMinSaturation {
                    sx += x; sy += y; n += 1
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
                x += step
            }
            y += step
        }
        guard n >= 3 else { return SelfMarker(position: CGPoint(x: 0.5, y: 0.5), found: false) }
        let area = CGFloat(n * step * step) / CGFloat(w * h)
        guard area <= config.selfMaxArea else {
            return SelfMarker(position: CGPoint(x: 0.5, y: 0.5), found: false)
        }
        let cx = CGFloat(sx) / CGFloat(n) / CGFloat(w)
        let cy = CGFloat(sy) / CGFloat(n) / CGFloat(h)
        let bandHeight = CGFloat(maxY - minY + 1) / CGFloat(h)
        let pos = CGPoint(x: cx, y: min(cy + bandHeight * 2.2, 0.95))
        return SelfMarker(position: pos, found: true)
    }

    private func hueOf(r: Int, g: Int, b: Int) -> Double {
        let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
        let maxV = max(rf, gf, bf), minV = min(rf, gf, bf), d = maxV - minV
        guard d > 0.001 else { return -1 }
        var h: Double
        if maxV == rf { h = ((gf - bf) / d).truncatingRemainder(dividingBy: 6) }
        else if maxV == gf { h = (bf - rf) / d + 2 }
        else { h = (rf - gf) / d + 4 }
        h *= 60
        if h < 0 { h += 360 }
        return h / 360
    }
}

enum Dodger {
    static func dodge(bullets: [Bullet], selfPosition: CGPoint = CGPoint(x: 0.5, y: 0.5),
                      config: DodgeConfig) -> CGPoint {
        var avoid = CGPoint.zero
        var weightSum: CGFloat = 0
        for b in bullets {
            let horizon: Double = 0.6
            var closest = b.position, bestDist: CGFloat = .infinity
            for t in stride(from: 0.0, through: horizon, by: 0.05) {
                let p = CGPoint(x: b.position.x + b.velocity.x * t,
                                y: b.position.y + b.velocity.y * t)
                let d = hypot(p.x - selfPosition.x, p.y - selfPosition.y)
                if d < bestDist { bestDist = d; closest = p }
            }
            guard bestDist < config.dangerRange else { continue }
            let toSelf = CGPoint(x: selfPosition.x - closest.x, y: selfPosition.y - closest.y)
            let len = max(hypot(toSelf.x, toSelf.y), 0.0001)
            let away = CGPoint(x: toSelf.x / len, y: toSelf.y / len)
            let speed = hypot(b.velocity.x, b.velocity.y)
            let urgency = 1 - min(bestDist / config.dangerRange, 1)
            let weight = (0.4 + urgency) * (1 + speed * config.crowdWeight)
            avoid.x += away.x * weight; avoid.y += away.y * weight
            weightSum += weight
        }
        guard weightSum > 0 else { return .zero }
        avoid.x /= weightSum; avoid.y /= weightSum
        let mag = min(hypot(avoid.x, avoid.y), 1) * config.dodgeStrength
        let n = max(hypot(avoid.x, avoid.y), 0.0001)
        return CGPoint(x: avoid.x / n * mag, y: avoid.y / n * mag)
    }
}