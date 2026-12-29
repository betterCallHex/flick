import AppKit

final class VolumeControl: NSStackView {
    var onToggleMute: (() -> Void)?
    var onSetVolume: ((Double) -> Void)?
    private let muteButton: NSButton
    private let slider = NSSlider(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)

    init(muteButton: NSButton) {
        self.muteButton = muteButton
        super.init(frame: .zero)
        muteButton.target = self
        muteButton.action = #selector(mutePressed)
        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.controlSize = .mini
        slider.trackFillColor = .white
        slider.setAccessibilityLabel("Volume")
        slider.widthAnchor.constraint(equalToConstant: 64).isActive = true
        spacing = 4
        setViews([muteButton, slider], in: .leading)
        setHuggingPriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) {
        fatalError("VolumeControl is created in code only")
    }

    var showsSlider = true {
        didSet { slider.isHidden = !showsSlider }
    }

    func update(volume: Double, isMuted: Bool) {
        slider.doubleValue = isMuted ? 0 : volume
        muteButton.image = NSImage(
            systemSymbolName: Self.symbolName(volume: volume, isMuted: isMuted),
            accessibilityDescription: isMuted ? "Unmute" : "Mute"
        )
    }

    static func symbolName(volume: Double, isMuted: Bool) -> String {
        guard !isMuted else { return "speaker.slash.fill" }
        switch volume {
        case ..<1: return "speaker.fill"
        case ..<50: return "speaker.wave.1.fill"
        default: return "speaker.wave.2.fill"
        }
    }

    @objc private func mutePressed() {
        onToggleMute?()
    }

    @objc private func sliderMoved() {
        onSetVolume?(slider.doubleValue)
    }
}
