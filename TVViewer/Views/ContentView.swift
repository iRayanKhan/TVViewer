import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        NavigationSplitView {
            SidebarView(captureManager: viewModel.captureManager)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 350)
        } detail: {
            ViewerPane(captureManager: viewModel.captureManager)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .inspector(isPresented: $viewModel.showInspector) {
            InspectorPane()
                .inspectorColumnWidth(min: 260, ideal: 300, max: 360)
        }
        .toolbar {
            Spacer()
            Button {
                viewModel.showInspector.toggle()
            } label: {
                Image(systemName: "sidebar.trailing")
            }
            .help("Toggle Inspector")
        }
        .frame(minWidth: 960, minHeight: 600)
    }
}
