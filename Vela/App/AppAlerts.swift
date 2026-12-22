import SwiftUI

/// Import results and library notices.
struct LibraryAlerts: ViewModifier {
    @Environment(AppModel.self) private var model
    let isActive: Bool

    func body(content: Content) -> some View {
        @Bindable var imports = model.imports
        @Bindable var library = model.library

        content
            .alert(
                "Import finished",
                isPresented: isActive ? $imports.isReportPresented : .constant(false),
                presenting: imports.report
            ) { _ in
                Button("OK") {}
            } message: { report in
                Text(message(for: report))
            }
            .alert(
                "Library",
                isPresented: isActive ? $library.isNoticePresented : .constant(false),
                presenting: library.notice
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(message)
            }
    }

    private func message(for report: ImportReport) -> String {
        let shown = report.failures.prefix(5).map { "\($0.fileName): \($0.reason)" }
        let hiddenCount = report.failures.count - shown.count
        let more = hiddenCount > 0 ? ["…and \(hiddenCount) more."] : []
        return ([report.summary] + shown + more).joined(separator: "\n\n")
    }
}

struct PlaybackErrorAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    let isActive: Bool

    func body(content: Content) -> some View {
        @Bindable var player = model.player

        content
            .alert(
                "Playback stopped",
                isPresented: isActive ? $player.isErrorPresented : .constant(false),
                presenting: player.errorMessage
            ) { _ in
                Button("OK") {}
            } message: { message in
                Text(message)
            }
    }
}
