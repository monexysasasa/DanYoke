// DanYoke/AutoPilot.swift — 回避方向を実際の操作に変える層
import UIKit
import CoreGraphics

final class AutoPilot {
    private var dragStart: CGPoint?
    private var lastDodge: CGPoint = .zero
    private var heldFor: Double = 0
    private let window: UIWindow
    private let threshold: CGFloat = 0.12
    private let holdTime: Double = 0.35

    init(window: UIWindow) { self.window = window }

    func update(dodge: CGPoint) {
        let mag = hypot(dodge.x, dodge.y)
        guard mag >= threshold else {
            release()
            lastDodge = .zero
            heldFor = 0
            return
        }

        let angle = atan2(dodge.y, dodge.x)
        let origin = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        let reach = min(mag, 1.0) * window.bounds.width * 0.22
        let target = CGPoint(x: origin.x + cos(angle) * reach,
                             y: origin.y + sin(angle) * reach)

        heldFor += 1.0 / 60.0
        if dragStart == nil {
            dragStart = origin
            send(.began, at: origin)
        }
        send(.moved, at: target)

        if heldFor > holdTime { send(.changed, at: target) }
        lastDodge = dodge
    }

    private func release() {
        guard dragStart != nil else { return }
        send(.ended, at: dragStart!)
        dragStart = nil
    }

    private func send(_ phase: TouchPhase, at point: CGPoint) {
        guard let start = dragStart else { return }
        let value = [UIPressureConfiguration.default,
                     UIInputVariableConfiguration(radiusX: 40, radiusY: 40,
                                                  force: phase == .changed ? 1.0 : 0.6)]
        let touch = UITouch()
        touch.setValue(start, forKey: "locationInWindow")
        touch.setValue(point, forKey: "locationInWindow")
        touch.setValue(phase.rawValue, forKey: "phase")
        touch.setValue(window, forKey: "window")
        if let event = UIEvent.event(withType: .touches,
                                     touches: [touch],
                                     usage: .default,
                                     data: value) {
            window.sendEvent(event)
        }
    }
}

final class DodgeBridge {
    static let shared = DodgeBridge()
    private let lock = NSLock()
    private var current: CGPoint = .zero
    private var stamp: CFTimeInterval = 0

    func publish(_ dodge: CGPoint) {
        lock.lock(); current = dodge; stamp = CACurrentMediaTime(); lock.unlock()
    }

    func read() -> CGPoint {
        lock.lock(); defer { lock.unlock() }
        guard CACurrentMediaTime() - stamp < 0.5 else { return .zero }
        return current
    }
}

