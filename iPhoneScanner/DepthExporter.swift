import Foundation
import ARKit
import simd

enum DepthExporter {
    static func makeExportURL(prefix: String, fileExtension: String) -> URL {
        let directory = exportsDirectory()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let timestamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        return directory.appendingPathComponent("\(prefix)-\(timestamp).\(fileExtension)")
    }

    static func writePLY(points: [SIMD3<Float>], faces: [SIMD3<Int>]?, to url: URL) throws {
        let hasFaces = faces?.isEmpty == false
        var header = "ply\nformat ascii 1.0\n"
        header += "element vertex \(points.count)\n"
        header += "property float x\nproperty float y\nproperty float z\n"
        if hasFaces, let faces {
            header += "element face \(faces.count)\n"
            header += "property list uchar int vertex_indices\n"
            header += "end_header\n"
            var body = String()
            body.reserveCapacity(points.count * 24 + faces.count * 16)
            for p in points {
                body += "\(p.x) \(p.y) \(p.z)\n"
            }
            for face in faces {
                body += "3 \(face.x) \(face.y) \(face.z)\n"
            }
            try (header + body).write(to: url, atomically: true, encoding: .utf8)
        } else {
            header += "end_header\n"
            var body = String()
            body.reserveCapacity(points.count * 24)
            for p in points {
                body += "\(p.x) \(p.y) \(p.z)\n"
            }
            try (header + body).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private static func exportsDirectory() -> URL {
        let fileManager = FileManager.default
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("Exports", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }
}

enum PointCloudGenerator {
    static func points(
        from depthMap: CVPixelBuffer,
        intrinsics: simd_float3x3,
        cameraTransform: simd_float4x4,
        sampleStride: Int
    ) -> [SIMD3<Float>] {
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }

        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        let rowStride = CVPixelBufferGetBytesPerRow(depthMap) / MemoryLayout<Float>.stride
        guard let baseAddress = CVPixelBufferGetBaseAddress(depthMap)?.assumingMemoryBound(to: Float.self) else {
            return []
        }

        let fx = intrinsics.columns.0.x
        let fy = intrinsics.columns.1.y
        let cx = intrinsics.columns.2.x
        let cy = intrinsics.columns.2.y

        var points: [SIMD3<Float>] = []
        points.reserveCapacity((width / sampleStride) * (height / sampleStride))

        for y in stride(from: 0, to: height, by: sampleStride) {
            let row = baseAddress + y * rowStride
            for x in stride(from: 0, to: width, by: sampleStride) {
                let depth = row[x]
                if !depth.isFinite || depth <= 0 { continue }

                let xNorm = (Float(x) - cx) / fx
                let yNorm = (Float(y) - cy) / fy
                let cameraPoint = SIMD4<Float>(xNorm * depth, yNorm * depth, depth, 1)
                let worldPoint = cameraTransform * cameraPoint
                points.append(SIMD3<Float>(worldPoint.x, worldPoint.y, worldPoint.z))
            }
        }

        return points
    }
}
