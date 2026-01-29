import SwiftUI
import ARKit
import RealityKit

struct ContentView: View {
    @EnvironmentObject private var sessionManager: ARSessionManager
    @State private var isSharing = false
    @State private var shareURL: URL?

    var body: some View {
        ZStack {
            ARViewContainer()
                .ignoresSafeArea()

            VStack(spacing: 12) {
                HStack {
                    Picker("Mode", selection: $sessionManager.mode) {
                        ForEach(ARSessionManager.CaptureMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(12)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                Text(sessionManager.statusMessage)
                    .font(.footnote)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                Spacer()

                Button {
                    sessionManager.captureDepth()
                } label: {
                    Text(sessionManager.mode == .faceID ? "Export Face Mesh (.ply)" : "Export Depth Point Cloud (.ply)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!sessionManager.canCapture)

                if let url = sessionManager.lastExportURL {
                    Text("Last export: \(url.lastPathComponent)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding()
        }
        .onChange(of: sessionManager.lastExportURL) { newValue in
            guard let url = newValue else { return }
            shareURL = url
            isSharing = true
        }
        .sheet(isPresented: $isSharing) {
            if let url = shareURL {
                ShareSheet(activityItems: [url])
            }
        }
    }
}

struct ARViewContainer: UIViewRepresentable {
    @EnvironmentObject private var sessionManager: ARSessionManager

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero)
        view.automaticallyConfigureSession = false
        sessionManager.attach(arView: view)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        // Session updates are driven by ARSessionManager.
    }
}

#Preview {
    ContentView()
        .environmentObject(ARSessionManager())
}
