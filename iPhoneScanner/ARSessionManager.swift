import Foundation
import ARKit
import RealityKit

final class ARSessionManager: NSObject, ObservableObject, ARSessionDelegate {
    enum CaptureMode: String, CaseIterable, Identifiable {
        case faceID = "Face ID"
        case lidar = "LiDAR"

        var id: String { rawValue }
    }

    @Published var mode: CaptureMode = .lidar {
        didSet { restartSession() }
    }
    @Published var statusMessage: String = "Initializing AR session..."
    @Published var lastExportURL: URL?
    @Published var canCapture: Bool = false

    private weak var arView: ARView?
    private var latestFrame: ARFrame?
    private var latestFaceAnchor: ARFaceAnchor?
    private var depthSupported = false
    private let exportQueue = DispatchQueue(label: "depth.export.queue", qos: .userInitiated)

    func attach(arView: ARView) {
        self.arView = arView
        arView.session.delegate = self
        restartSession()
    }

    func restartSession() {
        guard let arView else { return }
        latestFrame = nil
        latestFaceAnchor = nil
        canCapture = false

        arView.session.pause()

        switch mode {
        case .faceID:
            guard ARFaceTrackingConfiguration.isSupported else {
                updateStatus("Face ID (TrueDepth) is not available on this device.")
                return
            }

            let config = ARFaceTrackingConfiguration()
            config.isLightEstimationEnabled = true
            arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            updateStatus("Looking for a face...")

        case .lidar:
            guard ARWorldTrackingConfiguration.isSupported else {
                updateStatus("World tracking is not supported on this device.")
                return
            }

            let config = ARWorldTrackingConfiguration()
            config.environmentTexturing = .automatic
            if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
                config.sceneReconstruction = .mesh
            }

            depthSupported = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
                || ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth)

            if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
                config.frameSemantics.insert(.smoothedSceneDepth)
            } else if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                config.frameSemantics.insert(.sceneDepth)
            }

            arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            if depthSupported {
                updateStatus("Move the device to capture depth...")
            } else {
                updateStatus("LiDAR depth is not supported on this device.")
            }
        }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        latestFrame = frame

        switch mode {
        case .lidar:
            guard depthSupported else { return }
            let depthData = frame.smoothedSceneDepth ?? frame.sceneDepth
            let isReady = depthData?.depthMap != nil
            updateCaptureState(isReady, status: isReady ? "Depth ready. Tap export." : "Depth not available yet...")

        case .faceID:
            let faceAnchor = frame.anchors.compactMap { $0 as? ARFaceAnchor }.first
            latestFaceAnchor = faceAnchor
            let isReady = faceAnchor != nil
            updateCaptureState(isReady, status: isReady ? "Face mesh ready. Tap export." : "Position your face in view...")
        }
    }

    func captureDepth() {
        exportQueue.async {
            switch self.mode {
            case .lidar:
                self.exportLiDARDepth()
            case .faceID:
                self.exportFaceMesh()
            }
        }
    }

    private func exportLiDARDepth() {
        guard let frame = latestFrame else {
            updateStatus("No AR frame available yet.")
            return
        }

        guard let depthData = frame.smoothedSceneDepth ?? frame.sceneDepth else {
            updateStatus("Depth data not available. Ensure this device has LiDAR.")
            return
        }

        let depthMap = depthData.depthMap
        let intrinsics = frame.camera.intrinsics
        let cameraTransform = frame.camera.transform

        let points = PointCloudGenerator.points(
            from: depthMap,
            intrinsics: intrinsics,
            cameraTransform: cameraTransform,
            sampleStride: 2
        )

        guard !points.isEmpty else {
            updateStatus("Depth map contained no valid points.")
            return
        }

        let url = DepthExporter.makeExportURL(prefix: "lidar", fileExtension: "ply")
        do {
            try DepthExporter.writePLY(points: points, faces: nil, to: url)
            updateExport(url: url)
            updateStatus("Exported LiDAR point cloud (\(points.count) points).")
        } catch {
            updateStatus("Export failed: \(error.localizedDescription)")
        }
    }

    private func exportFaceMesh() {
        guard let faceAnchor = latestFaceAnchor else {
            updateStatus("No face mesh available yet.")
            return
        }

        let vertices = faceAnchor.geometry.vertices
        let triangleIndices = faceAnchor.geometry.triangleIndices
        let transform = faceAnchor.transform

        var points: [SIMD3<Float>] = []
        points.reserveCapacity(vertices.count)
        for vertex in vertices {
            let world = transform * SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1)
            points.append(SIMD3<Float>(world.x, world.y, world.z))
        }

        var faces: [SIMD3<Int>] = []
        faces.reserveCapacity(triangleIndices.count / 3)
        var index = 0
        while index + 2 < triangleIndices.count {
            let a = Int(triangleIndices[index])
            let b = Int(triangleIndices[index + 1])
            let c = Int(triangleIndices[index + 2])
            faces.append(SIMD3<Int>(a, b, c))
            index += 3
        }

        let url = DepthExporter.makeExportURL(prefix: "face", fileExtension: "ply")
        do {
            try DepthExporter.writePLY(points: points, faces: faces, to: url)
            updateExport(url: url)
            updateStatus("Exported face mesh (\(points.count) vertices).")
        } catch {
            updateStatus("Export failed: \(error.localizedDescription)")
        }
    }

    private func updateStatus(_ message: String) {
        DispatchQueue.main.async {
            self.statusMessage = message
        }
    }

    private func updateCaptureState(_ ready: Bool, status: String) {
        DispatchQueue.main.async {
            self.canCapture = ready
            self.statusMessage = status
        }
    }

    private func updateExport(url: URL) {
        DispatchQueue.main.async {
            self.lastExportURL = url
        }
    }
}
