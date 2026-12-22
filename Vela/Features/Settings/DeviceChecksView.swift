import SwiftUI
import UIKit

/// Shows whether the parts of Vela that re-signing can break survived on this iPhone, and
/// switches the app icon.
struct DeviceChecksView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var checks: [DeviceCheck] = []
    @State private var selectedIcon = AppIconChoice.standard
    @State private var iconError: String?

    var body: some View {
        List {
            Section {
                ForEach(checks) { check in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: check.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(check.passed ? .green : .red)
                            .accessibilityLabel(check.passed ? "Passed" : "Failed")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(check.title)
                            Text(check.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            } header: {
                Text("After signing")
            } footer: {
                Text("If one of these fails, send a screenshot of this screen.")
            }

            Section {
                ForEach(AppIconChoice.allCases) { choice in
                    Button {
                        Task { await select(choice) }
                    } label: {
                        HStack {
                            Text(choice.displayName)
                                .foregroundStyle(.primary)
                            Spacer()
                            if choice == selectedIcon {
                                Image(systemName: "checkmark")
                                    .accessibilityLabel("Selected")
                            }
                        }
                    }
                }
            } header: {
                Text("App icon")
            } footer: {
                if let iconError {
                    Text(iconError).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Device Checks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .onAppear {
            checks = DeviceCheck.run()
            selectedIcon = AppIconChoice(alternateIconName: UIApplication.shared.alternateIconName)
        }
    }

    private func select(_ choice: AppIconChoice) async {
        do {
            try await UIApplication.shared.setAlternateIconName(choice.alternateIconName)
            selectedIcon = choice
            iconError = nil
        } catch {
            iconError = "The icon couldn't be changed: \(error.localizedDescription)"
        }
    }
}
