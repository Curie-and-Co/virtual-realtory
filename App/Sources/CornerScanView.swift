import ARKit
import SceneKit
import simd
import ScanKit
import SwiftUI

/// Measures a room without LiDAR: point at the floor's corners, the ceiling, then the doors and windows.
struct CornerScanView: View {
    @ObservedObject var session: ScanSession
    let room: Room
    let done: (RoomShape) -> Void

    @State private var trace: CornerTrace?
    @State private var kind = Opening.Kind.door
    @State private var hint: String?
    @State private var photographing = false

    var body: some View {
        ZStack {
            CornerOverlay(session: session, trace: trace).ignoresSafeArea()
            if !photographing {
                Image(systemName: "plus.viewfinder")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.white)
                    .shadow(radius: 3)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 12) {
                Text(instruction)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                if let hint {
                    Text(hint)
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                }
                Spacer()
                controls
            }
            .padding()
        }
        .sensoryFeedback(.impact, trigger: trace?.corners.count)
        .sensoryFeedback(.success, trigger: trace?.shape?.openings.count)
    }

    private var instruction: String {
        guard let trace else {
            return session.floor == nil ? "Point your phone at the floor and move it slowly from side to side" : "Stand in the middle of the room, then start"
        }
        if photographing { return "Now walk around slowly and look at every wall" }
        switch trace.step {
        case .corners:
            return trace.corners.count < 3 ? "Point at a corner where the floor meets two walls, then mark it" : "Mark every corner in order. Finish on the first one"
        case .ceiling: return "Point at the top of any corner, where the ceiling starts"
        case .openings:
            return trace.firstMark == nil ? "Point at a bottom corner of each door and window, then mark it" : "Now the opposite top corner"
        }
    }

    @ViewBuilder private var controls: some View {
        if photographing, let shape = trace?.shape {
            let left = shape.wallsWithoutPhoto(session.photos).count
            PhotoCount(count: session.photos.count)
            Button(left == 0 ? "Finish room" : "Finish with \(left) \(left == 1 ? "wall" : "walls") not photographed") { done(shape) }
                .buttonStyle(.main)
                .disabled(session.photos.isEmpty)
        } else if let trace {
            if trace.step == .openings {
                Picker("What to mark", selection: $kind) {
                    Text("Door").tag(Opening.Kind.door)
                    Text("Window").tag(Opening.Kind.window)
                    Text("Open doorway").tag(Opening.Kind.opening)
                }
                .pickerStyle(.segmented)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
            }
            HStack {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    self.trace?.undo()
                    hint = nil
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.side)
                .disabled(trace.corners.isEmpty)
                Button("Mark") { mark() }
                    .buttonStyle(.main)
                    .disabled(session.tracking != .good)
                if trace.step == .openings {
                    Button("Next") {
                        photographing = true
                        hint = nil
                        session.beginPhotos(of: room.id)
                    }
                    .buttonStyle(.side)
                    .disabled(trace.firstMark != nil)
                }
            }
        } else {
            Button("Start") { trace = session.floor.map(CornerTrace.init) }
                .buttonStyle(.main)
                .disabled(session.floor == nil || session.tracking != .good)
        }
    }

    private func mark() {
        guard let ray = session.ray else { return }
        do {
            try trace?.mark(ray, as: kind)
            hint = nil
        } catch let problem as CornerTrace.Problem {
            hint = problem.advice
        } catch {}
    }
}

private extension CornerTrace.Problem {
    var advice: String {
        switch self {
        case .pointAtFloor: "Point lower, at the floor. Step closer if the corner is far away"
        case .tooClose: "That corner is already marked"
        case .wallsCross: "That would cross another wall. Mark corners in order around the room"
        case .tooSmall: "These corners don't make a room. Undo and try again"
        case .pointAtCorner: "Line up with one of the corners you marked"
        case .oddHeight: "Point at the line where the wall meets the ceiling"
        case .pointAtWall: "Point at a wall of this room"
        case .otherWall: "Both corners must be on the same wall"
        case .badOpening: "That was too small, or overlaps another one. Mark it again"
        }
    }
}

/// The camera picture with the outline drawn on it.
private struct CornerOverlay: UIViewRepresentable {
    let session: ScanSession
    let trace: CornerTrace?

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView()
        view.session = session.ar
        view.scene = SCNScene()
        return view
    }

    func updateUIView(_ view: ARSCNView, context: Context) {
        let root = view.scene.rootNode
        root.childNodes.filter { $0.name == "outline" }.forEach { $0.removeFromParentNode() }
        guard let trace else { return }
        let outline = SCNNode()
        outline.name = "outline"
        let place = { (p: PlanPoint, z: Double) in SCNVector3(Float(p.x), Float(z), Float(-p.y)) }
        let corners = trace.shape?.outline ?? trace.corners
        for corner in corners { outline.addChildNode(dot(at: place(corner, trace.floor))) }
        for (a, b) in zip(corners, corners.dropFirst()) { outline.addChildNode(bar(from: place(a, trace.floor), to: place(b, trace.floor))) }
        if let shape = trace.shape {
            outline.addChildNode(bar(from: place(corners.last!, trace.floor), to: place(corners[0], trace.floor)))
            for opening in shape.openings {
                let frame = [(opening.start, opening.bottom), (opening.end, opening.bottom), (opening.end, opening.top), (opening.start, opening.top)].map { place($0, $1) }
                for i in 0 ..< 4 { outline.addChildNode(bar(from: frame[i], to: frame[(i + 1) % 4])) }
            }
        }
        if let mark = trace.firstMark { outline.addChildNode(dot(at: place(mark.point, mark.height))) }
        root.addChildNode(outline)
    }

    private var paint: SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor(red: 0.94, green: 0.66, blue: 0.85, alpha: 1)
        return material
    }

    private func dot(at place: SCNVector3) -> SCNNode {
        let ball = SCNSphere(radius: 0.03)
        ball.materials = [paint]
        let node = SCNNode(geometry: ball)
        node.position = place
        return node
    }

    private func bar(from a: SCNVector3, to b: SCNVector3) -> SCNNode {
        let from = SIMD3<Float>(a.x, a.y, a.z), to = SIMD3<Float>(b.x, b.y, b.z)
        let way = to - from
        let tube = SCNCylinder(radius: 0.008, height: CGFloat(simd_length(way)))
        tube.materials = [paint]
        let node = SCNNode(geometry: tube)
        node.simdPosition = (from + to) / 2
        if simd_length(way) > 0 { node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(way)) }
        return node
    }
}
