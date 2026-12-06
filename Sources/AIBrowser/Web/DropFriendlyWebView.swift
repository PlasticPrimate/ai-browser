import AppKit
import UniformTypeIdentifiers
import WebKit

/// WKWebView subclass that reliably accepts macOS file & image drops (Finder files,
/// macOS screenshot thumbnails, Photos/Messages file promises, and raw image drags)
/// and delivers them to the active web page as real HTML5 DataTransfer File drops.
@MainActor
final class DropFriendlyWebView: WKWebView {
    var onToast: ((String) -> Void)?

    private static let extraDraggedTypes: [NSPasteboard.PasteboardType] = {
        var types: [NSPasteboard.PasteboardType] = [
            .fileURL,
            .png,
            .tiff,
            NSPasteboard.PasteboardType("public.jpeg"),
            NSPasteboard.PasteboardType("public.heic"),
            NSPasteboard.PasteboardType("public.webp"),
            NSPasteboard.PasteboardType("public.image"),
        ]
        types.append(contentsOf: NSFilePromiseReceiver.readableDraggedTypes.map {
            NSPasteboard.PasteboardType($0)
        })
        return types
    }()

    private static let rawImageTypes: [(NSPasteboard.PasteboardType, String, String)] = [
        (.png, "image.png", "image/png"),
        (NSPasteboard.PasteboardType("public.jpeg"), "image.jpg", "image/jpeg"),
        (NSPasteboard.PasteboardType("public.webp"), "image.webp", "image/webp"),
        (NSPasteboard.PasteboardType("public.heic"), "image.heic", "image/heic"),
        (.tiff, "image.png", "image/png"),
    ]

    private static let maxFileBytes = 50 * 1024 * 1024  // 50 MB per file

    private var handlingExternalFileDrag = false
    private var lastHoverDispatch = Date.distantPast
    private let promiseQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "local.aibrowser.filepromises"
        q.qualityOfService = .userInitiated
        return q
    }()

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes(registeredDraggedTypes + Self.extraDraggedTypes)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes(registeredDraggedTypes + Self.extraDraggedTypes)
    }

    // MARK: - NSDraggingDestination

    private func isExternalFileOrImageDrag(_ sender: any NSDraggingInfo) -> Bool {
        // Leave in-page drags (text selection, reordering DOM elements) to WebKit.
        if let src = sender.draggingSource as? NSView, src === self || src.isDescendant(of: self) {
            return false
        }
        let pb = sender.draggingPasteboard
        if pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return true
        }
        if pb.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil) {
            return true
        }
        if let types = pb.types {
            let set = Set(types)
            for (t, _, _) in Self.rawImageTypes where set.contains(t) {
                return true
            }
        }
        return false
    }

    private func domPoint(for sender: any NSDraggingInfo) -> (Double, Double) {
        let pt = convert(sender.draggingLocation, from: nil)
        let zoom = max(pageZoom, 0.1)
        let x = Double(pt.x / zoom)
        let y = Double((isFlipped ? pt.y : bounds.height - pt.y) / zoom)
        return (x, y)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if isExternalFileOrImageDrag(sender) {
            handlingExternalFileDrag = true
            let (x, y) = domPoint(for: sender)
            lastHoverDispatch = Date()
            dispatchHoverEvent("dragenter", x: x, y: y)
            dispatchHoverEvent("dragover", x: x, y: y)
            return .copy
        }
        handlingExternalFileDrag = false
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if handlingExternalFileDrag {
            let now = Date()
            if now.timeIntervalSince(lastHoverDispatch) > 0.08 {
                lastHoverDispatch = now
                let (x, y) = domPoint(for: sender)
                dispatchHoverEvent("dragover", x: x, y: y)
            }
            return .copy
        }
        return super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        if handlingExternalFileDrag {
            handlingExternalFileDrag = false
            dispatchHoverEvent("dragleave", x: -1, y: -1)
            return
        }
        super.draggingExited(sender)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if handlingExternalFileDrag { return true }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard handlingExternalFileDrag || isExternalFileOrImageDrag(sender) else {
            return super.performDragOperation(sender)
        }
        handlingExternalFileDrag = false
        let (x, y) = domPoint(for: sender)
        let pb = sender.draggingPasteboard

        // 1. Direct file URLs (Finder, Desktop, Downloads, VS Code, etc.)
        if let urls = pb.readObjects(forClasses: [NSURL.self],
                                     options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            let payloads = loadPayloads(from: urls)
            if !payloads.isEmpty {
                injectDrop(payloads: payloads, x: x, y: y)
                return true
            }
            return false
        }

        // 2. File promises (macOS Screenshot thumbnails, Photos, Messages, Mail, iCloud)
        if let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
           !receivers.isEmpty {
            fulfillPromises(receivers, x: x, y: y)
            return true
        }

        // 3. Raw image bytes on pasteboard (Preview, browsers, clipboard-style drags)
        if let payload = loadRawImagePayload(from: pb) {
            injectDrop(payloads: [payload], x: x, y: y)
            return true
        }

        return false
    }

    // MARK: - Payload loading

    private struct FilePayload {
        let name: String
        let mime: String
        let base64: String
    }

    private func loadPayloads(from urls: [URL]) -> [FilePayload] {
        var result: [FilePayload] = []
        var skippedDir = false
        var skippedLarge = false

        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                skippedDir = true
                continue
            }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > Self.maxFileBytes {
                skippedLarge = true
                continue
            }
            guard let data = try? Data(contentsOf: url) else { continue }
            let ext = url.pathExtension
            let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            result.append(FilePayload(name: url.lastPathComponent,
                                      mime: mime,
                                      base64: data.base64EncodedString()))
        }

        if result.isEmpty {
            if skippedLarge {
                onToast?("File is larger than 50 MB — use the site’s upload button")
            } else if skippedDir {
                onToast?("Folders can’t be dropped directly — drop files instead")
            }
        }
        return result
    }

    private func fulfillPromises(_ receivers: [NSFilePromiseReceiver], x: Double, y: Double) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ai-browser-drop-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for receiver in receivers {
            group.enter()
            receiver.receivePromisedFiles(atDestination: tempDir, options: [:], operationQueue: promiseQueue) { url, error in
                if error == nil {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else {
                try? FileManager.default.removeItem(at: tempDir)
                return
            }
            let payloads = self.loadPayloads(from: urls)
            try? FileManager.default.removeItem(at: tempDir)
            if !payloads.isEmpty {
                self.injectDrop(payloads: payloads, x: x, y: y)
            }
        }
    }

    private func loadRawImagePayload(from pb: NSPasteboard) -> FilePayload? {
        for (type, filename, mime) in Self.rawImageTypes {
            guard let raw = pb.data(forType: type), !raw.isEmpty else { continue }
            if type == .tiff {
                guard let rep = NSBitmapImageRep(data: raw),
                      let png = rep.representation(using: .png, properties: [:]) else { continue }
                return FilePayload(name: filename, mime: "image/png", base64: png.base64EncodedString())
            }
            return FilePayload(name: filename, mime: mime, base64: raw.base64EncodedString())
        }
        return nil
    }

    // MARK: - DOM bridge

    private func dispatchHoverEvent(_ eventType: String, x: Double, y: Double) {
        let js = """
        const dt = new DataTransfer();
        dt.items.add(new File([""], "upload", { type: "application/octet-stream" }));
        const target = (x >= 0 && y >= 0 ? document.elementFromPoint(x, y) : null) || document.body || document.documentElement;
        if (!target) return;
        target.dispatchEvent(new DragEvent(eventType, {
          bubbles: true, cancelable: true, dataTransfer: dt,
          clientX: Math.max(0, x), clientY: Math.max(0, y)
        }));
        """
        callAsyncJavaScript(js, arguments: ["eventType": eventType, "x": x, "y": y], in: nil, in: .page, completionHandler: nil)
    }

    private func injectDrop(payloads: [FilePayload], x: Double, y: Double) {
        let items: [[String: String]] = payloads.map {
            ["name": $0.name, "mime": $0.mime, "b64": $0.base64]
        }
        let js = """
        const dt = new DataTransfer();
        for (const item of items) {
          const bin = atob(item.b64);
          const bytes = new Uint8Array(bin.length);
          for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
          dt.items.add(new File([bytes], item.name, { type: item.mime }));
        }
        const target = document.elementFromPoint(x, y) || document.body || document.documentElement;
        if (!target) return;
        target.dispatchEvent(new DragEvent("dragenter", { bubbles: true, cancelable: true, dataTransfer: dt, clientX: x, clientY: y }));
        target.dispatchEvent(new DragEvent("dragover", { bubbles: true, cancelable: true, dataTransfer: dt, clientX: x, clientY: y }));
        const dropEvent = new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: dt, clientX: x, clientY: y });
        const notHandled = target.dispatchEvent(dropEvent);
        if (notHandled) {
          const inputs = Array.from(document.querySelectorAll('input[type="file"]'));
          const input = inputs.find(el => !el.disabled) || inputs[0];
          if (input) {
            input.files = dt.files;
            input.dispatchEvent(new Event("input", { bubbles: true }));
            input.dispatchEvent(new Event("change", { bubbles: true }));
          }
        }
        """
        callAsyncJavaScript(js, arguments: ["items": items, "x": x, "y": y], in: nil, in: .page) { _ in }
    }
}
