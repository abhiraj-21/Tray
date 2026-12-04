import Foundation

/// Locations on disk used by Tray.
enum AppPaths {
    /// `~/Library/Application Support/Tray`
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ensure(base.appendingPathComponent("Tray", isDirectory: true))
    }

    /// `~/Library/Application Support/Tray/CustomPet`
    static var customPet: URL {
        ensure(support.appendingPathComponent("CustomPet", isDirectory: true))
    }

    /// `~/Library/Application Support/Tray/Shelf`
    static var shelf: URL {
        ensure(support.appendingPathComponent("Shelf", isDirectory: true))
    }

    static var todos: URL { support.appendingPathComponent("todos.json") }
    static var habits: URL { support.appendingPathComponent("habits.json") }
    static var calendarAnswers: URL { support.appendingPathComponent("calendar-answers.json") }

    @discardableResult
    static func ensure(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
