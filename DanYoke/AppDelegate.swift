// DanYoke/AppDelegate.swift — 本体アプリ。配信の開始と設定だけを持つ
import UIKit
import ReplayKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = RootViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

enum Settings {
    private static let d = UserDefaults.standard
    static var strength: Double {
        get { d.object(forKey: "strength") as? Double ?? 0.85 }
        set { d.set(newValue, forKey: "strength") }
    }
    static var dangerRange: Double {
        get { d.object(forKey: "dangerRange") as? Double ?? 0.28 }
        set { d.set(newValue, forKey: "dangerRange") }
    }
}

final class RootViewController: UIViewController {

    private let stack = UIStackView()
    private let strengthLabel = UILabel()
    private let rangeLabel = UILabel()
    private let strengthSlider = UISlider()
    private let rangeSlider = UISlider()
    private let startButton = UIButton(type: .system)
    private let hint = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "弾除け"

        strengthSlider.minimumValue = 0; strengthSlider.maximumValue = 1
        strengthSlider.value = Float(Settings.strength)
        strengthSlider.addTarget(self, action: #selector(strengthChanged), for: .valueChanged)

        rangeSlider.minimumValue = 0.1; rangeSlider.maximumValue = 0.5
        rangeSlider.value = Float(Settings.dangerRange)
        rangeSlider.addTarget(self, action: #selector(rangeChanged), for: .valueChanged)

        startButton.setTitle("配信を開始", for: .normal)
        startButton.titleLabel?.font = .systemFont(ofSize: 20, weight: .bold)
        startButton.addTarget(self, action: #selector(startTapped), for: .touchUpInside)

        hint.text = "開始後、制御センターの画面配信から「弾除け」を選んでください。"
        hint.font = .footnote
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0

        stack.axis = .vertical
        stack.spacing = 18
        stack.alignment = .fill
        stack.addArrangedSubview(section("回避の強さ", strengthSlider, strengthLabel))
        stack.addArrangedSubview(section("警戒距離", rangeSlider, rangeLabel))
        stack.addArrangedSubview(startButton)
        stack.addArrangedSubview(hint)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        updateLabels()
    }

    private func section(_ title: String, _ control: UIView, _ label: UILabel) -> UIView {
        let t = UILabel(); t.text = title; t.font = .systemFont(ofSize: 15, weight: .semibold)
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        label.textColor = .secondaryLabel
        let s = UIStackView(); s.axis = .vertical; s.spacing = 4
        s.addArrangedSubview(t); s.addArrangedSubview(control); s.addArrangedSubview(label)
        return s
    }

    private func updateLabels() {
        strengthLabel.text = String(format: "%.2f", Double(strengthSlider.value))
        rangeLabel.text = String(format: "%.2f", Double(rangeSlider.value))
    }

    @objc private func strengthChanged() { Settings.strength = Double(strengthSlider.value); updateLabels() }
    @objc private func rangeChanged() { Settings.dangerRange = Double(rangeSlider.value); updateLabels() }

    @objc private func startTapped() {
        let picker = RPBroadcastActivityViewController()
        picker.broadcastFilter = { service in
            service.supportsServices ? [service] : []
        }
        picker.delegate = self
        present(picker, animated: true)
    }
}

extension RootViewController: RPBroadcastActivityViewControllerDelegate {
    func broadcastActivityViewController(_ vc: RPBroadcastActivityViewController,
                                          didFinishWith broadcast: RPBroadcastController?, error: Error?) {
        dismiss(animated: true)
        guard let broadcast else { return }
        broadcast.startBroadcast { _ in }
    }
}

