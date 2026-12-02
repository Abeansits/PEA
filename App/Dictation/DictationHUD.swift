import AppKit
import SwiftUI

/// What the small panel at the bottom of the screen shows.
@MainActor
final class DictationHUDModel: ObservableObject {
    enum Phase: Equatable {
        case listening
        /// Recording has stopped; the text is being finished.
        case working
        /// Something to read: why nothing was recorded, where the text went.
        case notice(String)
    }

    @Published var phase: Phase = .listening
    @Published var level: Float = 0
    @Published var text = ""
}

/// A panel that never takes focus or clicks, so typing and the insertion
/// point stay in the app being dictated into.
@MainActor
final class DictationHUD {
    let model = DictationHUDModel()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    private static let size = NSSize(width: 440, height: 64)

    func showListening() {
        model.text = ""
        model.level = 0
        present(.listening)
    }

    func showWorking() {
        present(.working)
    }

    /// Shows `message` for a few seconds.
    func flash(_ message: String, for duration: Duration = .seconds(3)) {
        present(.notice(message))
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        panel?.orderOut(nil)
    }

    private func present(_ phase: DictationHUDModel.Phase) {
        hideTask?.cancel()
        hideTask = nil
        model.phase = phase
        let panel = panel ?? makePanel()
        self.panel = panel
        // The screen the pointer is on is the one being looked at.
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: visible.midX - Self.size.width / 2, y: visible.minY + 96))
        }
        panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = NSHostingView(rootView: DictationHUDView(model: model))
        return panel
    }
}

private struct DictationHUDView: View {
    @ObservedObject var model: DictationHUDModel

    var body: some View {
        HStack(spacing: 12) {
            icon
                .frame(width: 28)
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(model.text.isEmpty && model.phase == .listening ? .white.opacity(0.6) : .white)
                .lineLimit(2)
                // Long dictation: the newest words are the ones worth seeing.
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .frame(width: 440, height: 64)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var label: String {
        switch model.phase {
        case .listening: model.text.isEmpty ? "Listening…  esc cancels" : model.text
        case .working: model.text.isEmpty ? "Finishing…" : model.text
        case .notice(let message): message
        }
    }

    @ViewBuilder private var icon: some View {
        switch model.phase {
        case .listening:
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(.red)
                        .frame(width: 4, height: barHeight(index))
                }
            }
            .animation(.easeOut(duration: 0.12), value: model.level)
        case .working:
            ProgressView()
                .controlSize(.small)
                .colorScheme(.dark)
        case .notice:
            Image(systemName: "mic.slash")
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    /// The middle bars move more, like a voice meter.
    private func barHeight(_ index: Int) -> CGFloat {
        let weights: [CGFloat] = [0.6, 1, 0.8, 0.5]
        return 6 + 22 * CGFloat(model.level) * weights[index]
    }
}
