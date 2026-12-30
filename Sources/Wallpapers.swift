// The wallpapers, and the page in the settings window where you pick one. The app has a small preview of
// each. The full picture, 6016 pixels wide, is downloaded from GitHub when you ask for it.
import AppKit
import CryptoKit
import ImageIO
import SwiftUI

struct Wallpaper: Identifiable, Equatable {
    let id: String
    let line: String
    let bytes: Int64
    let sha256: String

    static let all = [
        Wallpaper(id: "Almost", line: "One finger. One note. No contact.", bytes: 5_492_234, sha256: "1c31cbd08f44e310b2f3b53dc2b996bea4c0cf812377c3f915448ad26f2a4be1"),
        Wallpaper(id: "Reach", line: "Somebody saw your keyboard.", bytes: 2_256_601, sha256: "819c51741f9255d09ae830382f67ad48e8ab48fbf54e84b5c293ba97d39b99e2"),
        Wallpaper(id: "Monument", line: "Visible from space, and from the kitchen.", bytes: 6_204_154, sha256: "fdf1c4a9249b33c139a262689908ed50e31cb295dee5ab91329514110274ecf1"),
        Wallpaper(id: "Night Shift", line: "Your agents, at work. Every window is one of them.", bytes: 7_173_741, sha256: "08b0522674a35218db2fc0ac0a8a3068da18a1763b36b505870d7617d1fbd37d"),
        Wallpaper(id: "Agents", line: "All of them, from far away.", bytes: 8_722_770, sha256: "f7c8fa78a9ba110da1596079ee716acf41c1d7925bf6f6bc67b830b2be65118a"),
        Wallpaper(id: "Note", line: "Paper, tape, wall.", bytes: 6_807_165, sha256: "e5d917df9208690bcbd496c7e1ca26bbae42ee31ac0913a5489cf2a2d5e73b12"),
    ]
    static let source = URL(string: "https://github.com/benskaa/hands-off/releases/download/wallpapers/")!
    /// macOS reads the file again after every restart, so it is kept outside the app.
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Hands Off/Wallpapers")

    /// -2: the second set of pictures. Version 1.6 uses the first.
    private var fileName: String { id.replacingOccurrences(of: " ", with: "-") + "-2.heic" }
    var remote: URL { Self.source.appendingPathComponent(fileName) }
    var file: URL { Self.folder.appendingPathComponent(fileName) }
    var isHere: Bool { FileManager.default.fileExists(atPath: file.path) }
    var size: String { String(format: "%.1f MB", Double(bytes) / 1e6) }

    func preview(width: Int) -> CGImage? {
        guard let url = Bundle.main.url(forResource: id, withExtension: "jpg", subdirectory: "Wallpapers"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: width] as CFDictionary)
    }

    /// Puts a downloaded file in its place, if it is the right one.
    func keep(_ download: URL) throws {
        let hash = SHA256.hash(data: try Data(contentsOf: download)).map { String(format: "%02x", $0) }.joined()
        guard hash == sha256 else { throw CocoaError(.fileReadCorruptFile) }
        let files = FileManager.default
        try files.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? files.removeItem(at: file)
        try files.moveItem(at: download, to: file)
    }

    func use() throws {
        for screen in NSScreen.screens {
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])
        }
    }
}

/// The previews, read once each time the window opens, and the downloads.
final class WallpaperShelf: ObservableObject {
    @Published var small: [String: CGImage] = [:]
    @Published var large: [String: CGImage] = [:]
    @Published var chosen = Wallpaper.all[0]
    /// How far each running download is, 0 to 1.
    @Published var progress: [String: Double] = [:]
    /// What went wrong or right, for each picture.
    @Published var said: [String: String] = [:]
    private var watching: [String: NSKeyValueObservation] = [:]
    private let queue = DispatchQueue(label: "wallpapers", qos: .userInitiated)

    func load() {
        guard small.isEmpty else { return }
        // All the small ones first: they are quick, and the page looks empty without them.
        for wallpaper in Wallpaper.all {
            queue.async {
                let image = wallpaper.preview(width: 320)
                DispatchQueue.main.async { self.small[wallpaper.id] = image }
            }
        }
        for wallpaper in Wallpaper.all {
            queue.async {
                let image = wallpaper.preview(width: 1760)
                DispatchQueue.main.async { self.large[wallpaper.id] = image }
            }
        }
    }

    func download(_ wallpaper: Wallpaper) {
        let id = wallpaper.id
        guard progress[id] == nil else { return }
        progress[id] = 0
        said[id] = nil
        let task = URLSession.shared.downloadTask(with: wallpaper.remote) { url, response, error in
            var problem: String?
            if let url, (response as? HTTPURLResponse)?.statusCode == 200 {
                // The file is gone when this block ends, so it is moved here and not on the main thread.
                do { try wallpaper.keep(url) } catch CocoaError.fileReadCorruptFile { problem = "The download was damaged. Try again." } catch { problem = error.localizedDescription }
            } else {
                problem = error?.localizedDescription ?? "GitHub did not send the picture. Try again later."
            }
            DispatchQueue.main.async {
                self.watching[id] = nil
                self.progress[id] = nil
                self.said[id] = problem
            }
        }
        watching[id] = task.progress.observe(\.fractionCompleted) { [weak self] now, _ in
            let part = now.fractionCompleted
            DispatchQueue.main.async { if self?.progress[id] != nil { self?.progress[id] = part } }
        }
        task.resume()
    }

    func use(_ wallpaper: Wallpaper) {
        do { try wallpaper.use(); said[wallpaper.id] = "Done, on every display. Other Spaces keep the one they have." } catch { said[wallpaper.id] = error.localizedDescription }
    }
}

/// The chosen wallpaper behind the whole window, dark where the words are.
struct WallpaperBackdrop: View {
    @ObservedObject var shelf: WallpaperShelf

    var body: some View {
        ZStack {
            Color.black
            if let image = shelf.large[shelf.chosen.id] {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: Look.size.width, height: Look.size.height)
                    .clipped()
                    .id(shelf.chosen.id)
                    .transition(.opacity)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.94), location: 0), .init(color: .black.opacity(0.88), location: 0.42), .init(color: .black.opacity(0), location: 0.72)], startPoint: .leading, endPoint: .trailing)
        }
        .animation(.easeInOut(duration: 0.45), value: shelf.chosen)
        .animation(.easeInOut(duration: 0.45), value: shelf.large.count)
        .accessibilityHidden(true)
        .onAppear { shelf.load() }
    }
}

struct WallpaperPage: View {
    @ObservedObject var shelf: WallpaperShelf

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(108), spacing: 12), count: 3), spacing: 12) {
                ForEach(Wallpaper.all) { wallpaper in
                    let on = shelf.chosen == wallpaper
                    Button { shelf.chosen = wallpaper; shelf.said[wallpaper.id] = nil } label: {
                        ZStack {
                            Color(white: 0.08)
                            if let image = shelf.small[wallpaper.id] { Image(decorative: image, scale: 2).resizable() }
                        }
                        .frame(width: 108, height: 67.5)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? Color.white : Look.line, lineWidth: on ? 2 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(wallpaper.id)
                    .accessibilityLabel(wallpaper.id)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text(shelf.chosen.id).font(Look.font(40)).foregroundColor(.white).padding(.top, 26)
            Text(shelf.chosen.line).font(Look.font(16)).foregroundColor(Look.grey).padding(.top, 4)
            Group {
                if let part = shelf.progress[shelf.chosen.id] {
                    Button("Downloading, \(Int(part * 100))%") {}.disabled(true).monospacedDigit()
                } else if shelf.chosen.isHere {
                    Button("Set as wallpaper") { shelf.use(shelf.chosen) }
                } else {
                    Button("Download, \(shelf.chosen.size)") { shelf.download(shelf.chosen) }
                }
            }
            .buttonStyle(Pill())
            .padding(.top, 24)
            Text(shelf.said[shelf.chosen.id] ?? (shelf.chosen.isHere ? "" : "From GitHub, 6016 × 3760.")).font(Look.font(14)).foregroundColor(Look.grey).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
        }
    }
}
