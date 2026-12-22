import Foundation
import UIKit

/// The user's account: a name and a picture. Kept on this device (no password, no e-mail), so signing up
/// takes a few seconds. Gezi data lives in SwiftData independently of the profile, so signing out never
/// deletes trips.
struct UserProfile: Codable, Equatable {
    var name: String
    /// Avatar emoji; nil shows the initials.
    var emoji: String?
    /// Index into `Theme.avatarGradients`.
    var colorIndex: Int
    var createdAt: Date
    /// File name of the profile photo (see `ProfilePhotoStore`), if the user picked one.
    var photoFile: String?

    init(name: String, emoji: String? = nil, colorIndex: Int = 0, createdAt: Date = .now, photoFile: String? = nil) {
        self.name = name
        self.emoji = emoji
        self.colorIndex = colorIndex
        self.createdAt = createdAt
        self.photoFile = photoFile
    }

    /// "Burak Can" → "BC"
    var initials: String {
        name.split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
            .map { String($0).uppercased(with: Format.locale) }
            .joined()
    }

    var firstName: String {
        name.split(separator: " ").first.map(String.init) ?? name
    }

    var photo: UIImage? { photoFile.flatMap(ProfilePhotoStore.image(named:)) }

    /// 14 + initials = three full rows of five in the avatar editor.
    static let emojiChoices = ["🧳", "✈️", "🏖️", "🏔️", "🗺️", "🚗", "⛺️", "🚲", "📸", "🌍", "🌸", "☕️", "🐢", "🦊"]
}

/// Saves the profile photo as a small JPEG in Application Support (not in UserDefaults).
enum ProfilePhotoStore {
    private static let cache = NSCache<NSString, UIImage>()

    private static var directory: URL {
        let dir = URL.applicationSupportDirectory.appending(path: "Profile", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Stores a square-ish, downscaled copy and returns its file name.
    static func save(_ image: UIImage) -> String? {
        let name = "avatar-\(UUID().uuidString).jpg"
        guard let data = image.downscaled(maxPixel: 600).jpegData(compressionQuality: 0.85) else { return nil }
        do {
            try data.write(to: directory.appending(path: name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    static func image(named name: String) -> UIImage? {
        if let cached = cache.object(forKey: name as NSString) { return cached }
        guard let image = UIImage(contentsOfFile: directory.appending(path: name).path(percentEncoded: false)) else {
            return nil
        }
        cache.setObject(image, forKey: name as NSString)
        return image
    }

    static func delete(named name: String?) {
        guard let name else { return }
        cache.removeObject(forKey: name as NSString)
        try? FileManager.default.removeItem(at: directory.appending(path: name))
    }
}
