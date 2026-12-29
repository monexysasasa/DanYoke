// DanYokeExt/SampleHandler.swift — 画面を取得し、弾を読み、回避方向を重ねる
import ReplayKit
import CoreMedia
import CoreVideo
import UIKit

final class SampleHandler: RPBroadcastSampleHandler {

    private let detector = BulletDetector(config: DodgeConfig())
    private var lastTick: CFTimeInterval = 0
    private var selfPos: CGPoint = CGPoint(x: 0.5, y: 0.5)

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        broadcastSetupCompleted()
    }

    override func broadcastFinished() {
        finishBroadcast()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video,
              let pb = CMSampleBufferGetImageBuffer(sampleBuffer),
              let ts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer) else { return }

        let now = CACurrentMediaTime()
        guard now - lastTick >= 1.0 / 30.0 else { return }
        lastTick = now

        let marker = detector.findSelf(pixelBuffer: pb)
        if marker.found { selfPos = marker.position }

        let bullets = detector.detect(pixelBuffer: pb, timestamp: ts)
        let dodge = Dodger.dodge(bullets: bullets, selfPosition: selfPos,
                                 config: DodgeConfig())
        DodgeBridge.shared.publish(dodge)
        draw(overlayOn: pb, bullets: bullets, dodge: dodge, selfPosition: selfPos)
    }

    private func draw(overlayOn pb: CVPixelBuffer, bullets: [Bullet], dodge: CGPoint,
                      selfPosition: CGPoint) {
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let row = CVPixelBufferGetBytesPerRow(pb)
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        func blend(_ x: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int, _ a: Double) {
            guard x >= 0, y >= 0, x < w, y < h else { return }
            let i = y * row + x * 4
            ptr[i]     = UInt8(Double(ptr[i])     * (1 - a) + Double(r) * a)
            ptr[i + 1] = UInt8(Double(ptr[i + 1]) * (1 - a) + Double(g) * a)
            ptr[i + 2] = UInt8(Double(ptr[i + 2]) * (1 - a) + Double(b) * a)
        }

        for b in bullets {
            let cx = Int(b.position.x * CGFloat(w)), cy = Int(b.position.y * CGFloat(h))
            let r = Int(b.radius * CGFloat(w) / 120) + 2
            for dy in -r...r {
                for dx in -r...r {
                    let d = CGFloat(hypot(Double(dx), Double(dy)))
                    if abs(d - CGFloat(r)) < 1.2 { blend(cx + dx, cy + dy, 255, 60, 60, 0.85) }
                }
            }
        }

        let ox = Int(selfPosition.x * CGFloat(w)), oy = Int(selfPosition.y * CGFloat(h))
        let scale = CGFloat(w) * 0.18
        let ex = ox + Int(dodge.x * scale), ey = oy + Int(dodge.y * scale)
        let steps = max(abs(ex - ox), abs(ey - oy), 1)
        for s in 0...steps {
            let t = CGFloat(s) / CGFloat(steps)
            blend(ox + Int(CGFloat(ex - ox) * t), oy + Int(CGFloat(ey - oy) * t),
                  60, 255, 140, 0.9)
        }
    }
}

