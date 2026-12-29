import ARKit
import CoreImage
import SwiftUI

/// What the camera sees, drawn from the AR session's own pictures. ARKit's views are not used for this, because taking one of
/// them off the screen can disturb the session it shows.
struct CameraPreview: UIViewRepresentable {
    let ar: ARSession

    func makeUIView(context: Context) -> PreviewView { PreviewView(ar) }
    func updateUIView(_ view: PreviewView, context: Context) {}
    static func dismantleUIView(_ view: PreviewView, coordinator: ()) { view.stop() }

    final class PreviewView: UIView {
        private let ar: ARSession
        private let context = CIContext()
        private var link: CADisplayLink?
        private var shown = 0.0

        init(_ ar: ARSession) {
            self.ar = ar
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            layer.contentsGravity = .resizeAspectFill
            isAccessibilityElement = false
            let link = CADisplayLink(target: self, selector: #selector(showLatest))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        required init?(coder: NSCoder) { nil }

        func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func showLatest() {
            guard let frame = ar.currentFrame, frame.timestamp != shown else { return }
            shown = frame.timestamp
            // The sensor is mounted sideways. Half size is plenty behind the instructions.
            let picture = CIImage(cvPixelBuffer: frame.capturedImage).oriented(.right).transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
            layer.contents = context.createCGImage(picture, from: picture.extent)
        }
    }
}
