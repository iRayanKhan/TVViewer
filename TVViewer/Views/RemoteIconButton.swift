import SwiftUI

struct RemoteIconButton: View {
    @EnvironmentObject private var viewModel: AppViewModel

    let button: RemoteButton
    var prominent = false

    var body: some View {
        Button {
            Task {
                await viewModel.press(button)
            }
        } label: {
            Image(systemName: button.symbolName)
                .font(.system(size: prominent ? 20 : 18, weight: .semibold))
                .frame(width: 50, height: 40)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(prominent ? Color.accentColor : Color.gray.opacity(0.35))
        .help(button.title)
        .accessibilityLabel(button.title)
    }
}
