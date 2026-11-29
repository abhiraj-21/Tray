import Foundation
import Combine

/// Developer aid: `Tray --watch-downloads <folder>` prints the real-time values the notch bar is bound to.
@MainActor
enum DevDownloadWatch {
    private static var monitor: DownloadMonitor?
    private static var cancellables: Set<AnyCancellable> = []

    static func run(folder: URL) {
        let monitor = DownloadMonitor(directory: folder)
        self.monitor = monitor

        let report: () -> Void = {
            let value = monitor.progress.map { String(format: "%.2f", $0) } ?? "nil"
            print("active=\(monitor.isActive) progress=\(value)")
            fflush(stdout)
        }
        monitor.$progress.sink { _ in DispatchQueue.main.async(execute: report) }.store(in: &cancellables)
        monitor.$isActive.sink { _ in DispatchQueue.main.async(execute: report) }.store(in: &cancellables)

        monitor.start()
        print("watching \(folder.path)")
        fflush(stdout)
    }
}
