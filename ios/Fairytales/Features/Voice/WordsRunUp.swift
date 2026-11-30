import SwiftUI
import UIKit

/// Lets the words of a scrolled field run on up past the field's own top, by `extra` points, or
/// stops them that far short of it when `extra` is below zero.
///
/// SwiftUI's field cuts its text off at its own edge and has no setting for it, so this finds the
/// text view next to it. It only acts while the text is scrolled: at rest the field is left
/// exactly as SwiftUI made it, so nothing about its place or its size changes.
struct WordsRunUp: UIViewRepresentable {
    let extra: CGFloat
    /// How far the visible area reaches past the field on either side, and the rounding of its
    /// top corners: the words stay inside the curve of the card they run up into.
    var sides: CGFloat = 0
    var corner: CGFloat = 0
    /// Only so a change of the words brings a look at the field.
    let words: String

    func makeUIView(context: Context) -> Finder {
        let finder = Finder()
        finder.isUserInteractionEnabled = false
        return finder
    }

    func updateUIView(_ finder: Finder, context: Context) {
        finder.extra = extra
        finder.sides = sides
        finder.corner = corner
        finder.lookForTheField()
    }

    final class Finder: UIView {
        var extra: CGFloat = 0
        var sides: CGFloat = 0
        var corner: CGFloat = 0
        private weak var field: UITextView?
        private var watch: NSKeyValueObservation?
        private let visible = CAShapeLayer()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            lookForTheField()
        }

        /// A moment later: on the first update the field isn't in the window yet.
        func lookForTheField() {
            DispatchQueue.main.async { [weak self] in
                self?.attach()
            }
        }

        private func attach() {
            // Already found: the pictures may have come or gone while the text stood still.
            if let field {
                follow(field)
                return
            }
            guard let found = nearestField() else { return }
            field = found
            visible.fillColor = UIColor.black.cgColor
            watch = found.observe(\.contentOffset, options: [.initial]) { [weak self] field, _ in
                MainActor.assumeIsolated {
                    self?.follow(field)
                }
            }
        }

        private func nearestField() -> UITextView? {
            var ancestor = superview
            while let view = ancestor {
                if let found = view.firstTextView {
                    return found
                }
                ancestor = view.superview
            }
            return nil
        }

        private func follow(_ field: UITextView) {
            let offset = field.contentOffset.y
            guard offset > 0 else {
                field.layer.mask = nil
                field.clipsToBounds = true
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // The mask lives in the scrolled coordinates, so it moves along with the offset.
            let area = CGRect(x: -sides, y: offset - extra, width: field.bounds.width + 2 * sides, height: field.bounds.height + extra)
            visible.path = UIBezierPath(
                roundedRect: area,
                byRoundingCorners: [.topLeft, .topRight],
                cornerRadii: CGSize(width: corner, height: corner)
            ).cgPath
            field.clipsToBounds = false
            field.layer.mask = visible
            CATransaction.commit()
        }
    }
}

private extension UIView {
    var firstTextView: UITextView? {
        (self as? UITextView) ?? subviews.lazy.compactMap(\.firstTextView).first
    }
}

#Preview {
    @Previewable @State var text = (1 ... 12).map { "Line \($0)" }.joined(separator: "\n")
    TextField("Words", text: $text, axis: .vertical)
        .lineLimit(1 ... 7)
        .background(WordsRunUp(extra: 13, words: text))
        .padding(40)
}
