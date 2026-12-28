import ScanKit
import SwiftUI

/// The floor plan of the rooms scanned so far.
struct PlanView: View {
    let rooms: [Room]
    /// Walls to point out, by number, when a single room is shown.
    var marked: [Int] = []

    var body: some View {
        Canvas { context, size in
            let shapes = rooms.compactMap { room in room.shape.map { (room, $0) } }
            let corners = shapes.flatMap(\.1.outline)
            guard let x0 = corners.map(\.x).min(), let x1 = corners.map(\.x).max(), let y0 = corners.map(\.y).min(), let y1 = corners.map(\.y).max() else { return }
            let scale = min((size.width - 24) / max(x1 - x0, 1), (size.height - 24) / max(y1 - y0, 1))
            let place = { (p: PlanPoint) in
                CGPoint(x: size.width / 2 + (p.x - (x0 + x1) / 2) * scale, y: size.height / 2 - (p.y - (y0 + y1) / 2) * scale)
            }
            for (room, shape) in shapes {
                var outline = Path()
                outline.addLines(shape.outline.map(place))
                outline.closeSubpath()
                context.fill(outline, with: .color(.accentColor.opacity(0.1)))
                context.stroke(outline, with: .color(.primary), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                for index in marked where shape.walls.indices.contains(index) {
                    let wall = shape.walls[index]
                    context.stroke(Path { $0.addLines([place(wall.start), place(wall.end)]) }, with: .color(.orange), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                }
                for opening in shape.openings {
                    let line = Path { $0.addLines([place(opening.start), place(opening.end)]) }
                    context.stroke(line, with: .color(Color(.secondarySystemGroupedBackground)), lineWidth: 5)
                    if opening.kind == .window { context.stroke(line, with: .color(.primary), lineWidth: 1) }
                }
                if rooms.count > 1 {
                    let label = context.resolve(Text(room.name).font(.caption2.weight(.medium)))
                    let spot = place(shape.labelSpot)
                    if label.measure(in: size).width < shape.width * scale { context.draw(label, at: spot) }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Floor plan of \(rooms.filter { $0.shape != nil }.map(\.name).formatted())")
    }
}

extension RoomShape {
    var width: Double { (outline.map(\.x).max() ?? 0) - (outline.map(\.x).min() ?? 0) }
    var depth: Double { (outline.map(\.y).max() ?? 0) - (outline.map(\.y).min() ?? 0) }

    /// The middle, or for an L-shaped room the middle of its longest wall, a little way in.
    var labelSpot: PlanPoint {
        let middle = PlanPoint(outline.map(\.x).reduce(0, +) / Double(outline.count), outline.map(\.y).reduce(0, +) / Double(outline.count))
        guard outline.count > 4 || !contains(outline, middle), let wall = walls.max(by: { $0.length < $1.length }) else { return middle }
        let inward = PlanPoint(-(wall.end.y - wall.start.y) / wall.length, (wall.end.x - wall.start.x) / wall.length)
        let spot = PlanPoint(wall.middle.x + inward.x * 0.5, wall.middle.y + inward.y * 0.5)
        return contains(outline, spot) ? spot : middle
    }

    /// In the reader's own units, such as 17 × 14 ft.
    var sizeText: String {
        let metric = Locale.current.measurementSystem == .metric
        let number = { (metres: Double) in
            (metric ? metres : metres / 0.3048).formatted(.number.precision(.fractionLength(metric ? 1 : 0)))
        }
        return "\(number(width)) × \(number(depth)) \(metric ? "m" : "ft")"
    }
}
