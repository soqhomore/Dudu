import AppKit
import SwiftUI

/// The one-color mole mark. Loaded as a template image so it follows the text color
/// (black in light mode, white in dark mode) like an SF Symbol.
struct MoleGlyph: View {
    var size: CGFloat

    // The 18pt artwork has hand-tuned 1x/2x pixels; larger sizes scale the 512px master.
    private static let small = templateImage(named: "MoleGlyph")
    private static let large = templateImage(named: "MoleGlyphLarge")

    var body: some View {
        if let image = size <= 24 ? Self.small ?? Self.large : Self.large {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityLabel("두두")
        }
    }

    private static func templateImage(named name: String) -> NSImage? {
        let image = NSImage(named: name)
        image?.isTemplate = true
        return image
    }
}

/// An empty state led by the mole, for "nothing left to clean" moments.
struct MoleEmptyState<Actions: View>: View {
    var title: String
    var message: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
            } icon: {
                MoleGlyph(size: 64).foregroundStyle(.secondary)
            }
        } description: {
            if let message { Text(message) }
        } actions: {
            actions
        }
        // Fill the space left under a screen's header so the mole sits in the middle.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension MoleEmptyState where Actions == EmptyView {
    init(title: String, message: String? = nil) {
        self.init(title: title, message: message) { EmptyView() }
    }
}
