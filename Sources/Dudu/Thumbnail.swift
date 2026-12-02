import QuickLookThumbnailing
import SwiftUI

/// A Quick Look thumbnail, falling back to the Finder icon while it loads or if none exists.
struct Thumbnail: View {
    let url: URL
    var side: CGFloat = 36

    @State private var image: NSImage?

    var body: some View {
        Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .task(id: url) { await load() }
    }

    private func load() async {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: side, height: side),
            scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        if let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            image = representation.nsImage
        }
    }
}
