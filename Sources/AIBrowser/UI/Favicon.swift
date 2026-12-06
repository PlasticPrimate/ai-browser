import SwiftUI
import AppKit

@MainActor
final class FaviconStore: ObservableObject {
    static let shared = FaviconStore()
    @Published private(set) var images: [String: NSImage] = [:]
    private var inflight: Set<String> = []

    private let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("AI Browser/Favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    func load(_ host: String) async {
        guard images[host] == nil, !inflight.contains(host) else { return }
        inflight.insert(host)
        defer { inflight.remove(host) }

        let file = dir.appendingPathComponent(host + ".png")
        if let img = NSImage(contentsOf: file) {
            images[host] = img
            return
        }
        guard let url = URL(string: "https://www.google.com/s2/favicons?domain=\(host)&sz=128"),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let img = NSImage(data: data) else { return }
        try? data.write(to: file)
        images[host] = img
    }
}

struct FaviconView: View {
    let site: AISite
    var size: CGFloat = Theme.favicon
    @ObservedObject private var store = FaviconStore.shared

    var body: some View {
        Group {
            if let img = store.images[site.host] {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            } else {
                Text(site.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.72, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .frame(width: size, height: size)
        .task(id: site.host) { await store.load(site.host) }
    }
}
