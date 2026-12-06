import SwiftUI
import UIKit

/// Waze-style keyboard accessory strip hosted in a native `UIInputView` so it
/// rides cleanly above the iOS software keyboard in both Editor and Terminal.
final class KeyboardAccessoryInputView: UIInputView {
    private let hostingController: UIHostingController<KeyboardAccessoryStripView>

    init(controller: KeyboardAccessoryController) {
        let root = KeyboardAccessoryStripView(controller: controller)
        self.hostingController = UIHostingController(rootView: root)
        super.init(
            frame: CGRect(x: 0, y: 0, width: 390, height: IDETheme.recommendedHitTarget + 6),
            inputViewStyle: .keyboard
        )
        allowsSelfSizing = true
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = UIColor(IDETheme.thumbBar)

        hostingController.view.backgroundColor = .clear
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingController.view)

        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: IDETheme.recommendedHitTarget + 6)
    }
}

struct KeyboardAccessoryStripView: View {
    @ObservedObject var controller: KeyboardAccessoryController

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: IDETheme.minimumGap) {
                    ForEach(controller.keys) { key in
                        accessoryButton(key)
                    }
                    if let onOpenCustomizer = controller.onOpenCustomizer {
                        Button {
                            Haptics.light()
                            onOpenCustomizer()
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(IDETheme.secondary)
                                .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                                .background(
                                    IDETheme.chassis,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(IDETheme.border, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Customize keyboard toolbar")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
        }
        .frame(height: IDETheme.recommendedHitTarget + 6)
        .frame(maxWidth: .infinity)
        .background(IDETheme.thumbBar)
        .overlay(alignment: .top) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    private func accessoryButton(_ key: KeyboardAccessoryKey) -> some View {
        let isActive = controller.isModifierActive(key.action)
        let isStickyModifier = key.isModifier

        return Button {
            controller.trigger(key)
        } label: {
            HStack(spacing: 4) {
                if let systemImage = key.systemImage, !isArrowOrSymbolOnly(key) {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                }
                if let systemImage = key.systemImage, isArrowOrSymbolOnly(key) {
                    Image(systemName: systemImage)
                        .font(.system(size: 14, weight: .semibold))
                } else {
                    Text(key.label)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                }
            }
            .padding(.horizontal, key.label.count > 2 && !isArrowOrSymbolOnly(key) ? 10 : 6)
            .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
            .foregroundStyle(isActive ? IDETheme.onAccent : IDETheme.primary)
            .background(
                isActive ? IDETheme.azure : IDETheme.elevated,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        isActive ? IDETheme.azure : (isStickyModifier ? IDETheme.borderStrong : IDETheme.border),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key.label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func isArrowOrSymbolOnly(_ key: KeyboardAccessoryKey) -> Bool {
        switch key.action {
        case .up, .down, .left, .right, .undo, .redo, .dismissKeyboard:
            return true
        default:
            return false
        }
    }
}
