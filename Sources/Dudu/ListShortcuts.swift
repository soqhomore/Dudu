import QuickLook
import SwiftUI

/// Finder-style Space key: toggles Quick Look for the selected files.
/// (⌘⌫ is a keyboard shortcut on each screen's "휴지통으로" button, so it keeps its confirmation.)
struct QuickLookOnSpace: ViewModifier {
    let selectedURLs: [URL]

    @State private var previewURL: URL?

    func body(content: Content) -> some View {
        content
            .onKeyPress(.space) {
                guard let first = selectedURLs.first else { return .ignored }
                previewURL = previewURL == nil ? first : nil
                return .handled
            }
            .quickLookPreview($previewURL, in: selectedURLs)
    }
}

extension View {
    func quickLookOnSpace(_ selectedURLs: [URL]) -> some View {
        modifier(QuickLookOnSpace(selectedURLs: selectedURLs))
    }
}
