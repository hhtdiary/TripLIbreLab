import SwiftUI
import UIKit

/// Handwritten text that grows with what is written. A UITextView, because the page has to follow the cursor while the
/// keyboard covers half of it, and every line must be equally tall for the ruled lines to fit any script.
struct HandText: View {
    let label: String
    let prompt: String
    var minimumLines = 1
    var isRuled = false
    var identifier: String?
    var onFocus: () -> Void = {}
    @Binding var text: String
    @ScaledMetric(relativeTo: .body) private var size = 21

    static func font(_ size: CGFloat) -> UIFont { UIFont(name: "BradleyHandITCTT-Bold", size: size) ?? .systemFont(ofSize: size) }

    var body: some View {
        let font = Self.font(size), line = (font.lineHeight + 7).rounded()
        HandTextView(label: label, identifier: identifier, font: font, line: line, minimumLines: minimumLines, onFocus: onFocus, text: $text)
            .background(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt).font(Font(font)).foregroundStyle(Ink.soft).lineLimit(1).padding(.top, 7).accessibilityHidden(true)
                }
            }
            .background(alignment: .top) {
                if isRuled {
                    Canvas { context, area in
                        for y in stride(from: line + font.descender + 4, through: area.height, by: line) {
                            context.fill(Path(CGRect(x: 0, y: y, width: area.width, height: 1)), with: .color(Ink.rule))
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
    }
}

private struct HandTextView: UIViewRepresentable {
    let label: String
    let identifier: String?
    let font: UIFont
    let line: CGFloat
    let minimumLines: Int
    let onFocus: () -> Void
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.tintColor = UIColor(Ink.pen)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = context.coordinator
        context.coordinator.follow(view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        view.accessibilityLabel = label
        view.accessibilityIdentifier = identifier
        let fontChanged = context.coordinator.font != font
        guard fontChanged || view.text != text else { return }
        context.coordinator.font = font
        let lines = NSMutableParagraphStyle()
        lines.minimumLineHeight = line
        lines.maximumLineHeight = line
        let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(Ink.main), .paragraphStyle: lines]
        view.attributedText = NSAttributedString(string: text, attributes: style)
        view.typingAttributes = style
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: max(height.rounded(.up), line * CGFloat(minimumLines), 44))
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var parent: HandTextView
        var font: UIFont?
        private weak var view: UITextView?

        init(_ parent: HandTextView) { self.parent = parent }

        func follow(_ view: UITextView) {
            self.view = view
            NotificationCenter.default.addObserver(self, selector: #selector(showCursor), name: UIResponder.keyboardDidShowNotification, object: nil)
        }

        func textViewDidBeginEditing(_ view: UITextView) { parent.onFocus() }
        func textViewDidChange(_ view: UITextView) { parent.text = view.text }
        func textViewDidChangeSelection(_ view: UITextView) { showCursor() }

        @objc private func showCursor() {
            // After layout, so a line that was just added already has its place.
            DispatchQueue.main.async { [weak self] in
                guard let view = self?.view, view.isFirstResponder, let cursor = view.selectedTextRange?.end else { return }
                var page = view.superview
                while let next = page, !(next is UIScrollView) { page = next.superview }
                guard let page = page as? UIScrollView else { return }
                page.scrollRectToVisible(view.convert(view.caretRect(for: cursor), to: page).insetBy(dx: 0, dy: -28), animated: true)
            }
        }
    }
}
