import CoreGraphics

@MainActor
final class ThumbnailCache {
    static let byteLimit = 32 * 1024 * 1024

    private struct Entry {
        let image: CGImage
        let bytes: Int
    }

    private var entries: [PreviewWindowIdentity: Entry] = [:]
    private var order: [PreviewWindowIdentity] = []
    private(set) var totalBytes = 0

    func image(for key: PreviewWindowIdentity) -> CGImage? {
        guard let entry = entries[key] else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        return entry.image
    }

    func insert(_ image: CGImage, for key: PreviewWindowIdentity) {
        let (bytes, overflow) = image.bytesPerRow.multipliedReportingOverflow(by: image.height)
        guard !overflow, bytes <= Self.byteLimit else { return }
        remove(key)
        while totalBytes > Self.byteLimit - bytes, let oldest = order.first {
            remove(oldest)
        }
        entries[key] = Entry(image: image, bytes: bytes)
        order.append(key)
        totalBytes += bytes
    }

    func remove(_ key: PreviewWindowIdentity) {
        guard let entry = entries.removeValue(forKey: key) else { return }
        order.removeAll { $0 == key }
        totalBytes -= entry.bytes
    }

    func retainOnly(_ live: Set<PreviewWindowIdentity>) {
        for key in order where !live.contains(key) { remove(key) }
    }

    func removeAll() {
        entries.removeAll()
        order.removeAll()
        totalBytes = 0
    }
}
