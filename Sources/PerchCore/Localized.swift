import Foundation

/// Looks text up in the app's language. `%@` stands for each argument in turn, and `%1$@` for a
/// given one, because languages order words differently. SwiftUI does the same for its own text.
public func localized(_ key: String, _ arguments: String...) -> String {
    var text = NSLocalizedString(key, comment: "")
    for (index, argument) in arguments.enumerated() {
        if let range = text.range(of: "%\(index + 1)$@") ?? text.range(of: "%@") {
            text.replaceSubrange(range, with: argument)
        }
    }
    return text
}
