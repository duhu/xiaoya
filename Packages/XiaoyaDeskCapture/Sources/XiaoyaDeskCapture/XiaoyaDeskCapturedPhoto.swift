import CoreGraphics
import Foundation

// MARK: - Unified OS-Level Desk Capture Result

public struct XiaoyaDeskCapturedPhoto: Sendable {
    public let image: CGImage
    public let jpegData: Data
    public let mimeType: String
    public let sourceLabel: String

    public init(image: CGImage, jpegData: Data, mimeType: String = "image/jpeg", sourceLabel: String) {
        self.image = image
        self.jpegData = jpegData
        self.mimeType = mimeType
        self.sourceLabel = sourceLabel
    }
}
