import Foundation

/// What can happen to files dropped on the notch.
public enum DropAction: String, CaseIterable, Identifiable, Sendable {
    case shelf, airDrop, zip, convertToPNG, trash

    public var id: String { rawValue }

    public var title: String { localized(englishTitle) }

    private var englishTitle: String {
        switch self {
        case .shelf: "Shelf"
        case .airDrop: "AirDrop"
        case .zip: "Zip"
        case .convertToPNG: "Make PNG"
        case .trash: "Trash"
        }
    }

    public var symbolName: String {
        switch self {
        case .shelf: "tray.and.arrow.down"
        case .airDrop: "paperplane"
        case .zip: "doc.zipper"
        case .convertToPNG: "photo"
        case .trash: "trash"
        }
    }

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "heic", "tiff", "tif", "gif", "bmp", "webp"]

    /// Images that are not already PNG.
    public static func convertible(_ files: [URL]) -> [URL] {
        files.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
    }
}

/// A name in `folder` that is not taken: "Photos.zip", then "Photos 2.zip", and so on.
public func availableURL(
    in folder: URL, name: String, extension ext: String, exists: (URL) -> Bool
) -> URL {
    var number = 1
    while true {
        let candidate = folder.appendingPathComponent(number == 1 ? "\(name).\(ext)" : "\(name) \(number).\(ext)")
        if !exists(candidate) { return candidate }
        number += 1
    }
}
