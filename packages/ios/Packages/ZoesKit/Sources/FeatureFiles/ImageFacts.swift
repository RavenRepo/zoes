import Foundation
import ImageIO

/// Read from the header, without decoding.
enum ImageFacts {
    static func pixels(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (width, height)
    }

    static func format(_ mime: String?) -> String? {
        guard let subtype = mime?.split(separator: "/").last else { return nil }
        return subtype.split(separator: "+").first.map { $0.uppercased() }
    }

    /// `time` is Unix milliseconds.
    static func changed(_ mtime: Int, now: Date = .now) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: Date(timeIntervalSince1970: Double(mtime) / 1000), relativeTo: now)
    }
}
