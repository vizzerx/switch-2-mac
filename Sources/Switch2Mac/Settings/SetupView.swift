import Switch2Core
import SwiftUI

/// Walks through the permissions and the first connection.
struct SetupView: View {
    let model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                Text(tr("Set Up \(AppInfo.name)")).font(.title.bold())
                Text(tr("Two permissions, then your controller.")).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                accessibility
                Divider().padding(.leading, 56)
                bluetooth
                Divider().padding(.leading, 56)
                controller
            }
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 14))
            if model.needsSync { SyncHint() }
            HStack {
                Text(tr("You can come back here from Settings › General.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(isComplete ? tr("Done") : tr("Later"), action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .fixedSize()
        .task {
            // macOS does not announce every permission change
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var isComplete: Bool { model.canPostKeys && model.bluetoothAccess == .allowed && model.isConnected }

    private var accessibility: some View {
        SetupStep(
            number: 1, title: tr("Accessibility"), isDone: model.canPostKeys,
            detail: model.hasRequestedKeys && !model.canPostKeys
                ? tr("Turn on \(AppInfo.name) in the Accessibility list. This step completes by itself.")
                : tr("Lets the app press keys and create the game controller.")
        ) {
            Button(model.hasRequestedKeys ? tr("Open System Settings") : tr("Allow…"), action: model.requestKeyPermission)
        }
    }

    private var bluetooth: some View {
        SetupStep(
            number: 2, title: tr("Bluetooth"), isDone: model.bluetoothAccess == .allowed,
            detail: model.bluetoothAccess == .denied
                ? tr("Turn on \(AppInfo.name) in the Bluetooth list.")
                : tr("Connects to the controller.")
        ) {
            Button(model.bluetoothAccess == .denied ? tr("Open System Settings") : tr("Allow…"), action: model.requestBluetooth)
        }
    }

    private var controller: some View {
        SetupStep(
            number: 3, title: model.isConnected ? model.phase.title : tr("Controller"), isDone: model.isConnected,
            detail: model.isWired ? tr("Connected by cable.") : model.isConnected ? tr("Connected. Hold SYNC again each time you want to reconnect.")
                : model.phase == .idle ? model.connectionError ?? tr("Press Connect, then hold the small SYNC button on the controller.")
                : tr("Hold the small SYNC button on the controller until its lights sweep. Other buttons only call the console.")
        ) {
            if model.phase != .idle { ProgressView().controlSize(.small) }
            Button(model.phase == .idle ? tr("Connect") : tr("Cancel"), action: model.toggleConnection)
                .disabled(model.bluetoothAccess != .allowed || model.isWired)
        }
    }
}

private struct SetupStep<Action: View>: View {
    let number: Int
    let title: String
    let isDone: Bool
    let detail: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle")
                .font(.system(size: 26))
                .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .frame(width: 28)
                .accessibilityLabel(isDone ? tr("Done") : tr("Step \(number)"))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if !isDone { action }
        }
        .padding(14)
        .frame(minHeight: 64)
    }
}
