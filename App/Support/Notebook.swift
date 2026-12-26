import SwiftUI

/// Colours and type of the notebook. Blue ink is recorded, red is hypothetical, handwriting is the person's own.
enum Ink {
    static let desk = Color(hex: 0x1C2160)
    static let paper = Color(hex: 0xFCFDFF)
    static let grid = Color(hex: 0xDFE9FF)
    static let rule = Color(hex: 0xA9BDF0)
    static let main = Color(hex: 0x1A2070)
    static let soft = Color(hex: 0x46508F)
    static let pen = Color(hex: 0x2A35C8)
    static let faint = Color(hex: 0xAEB8EA)
    static let margin = Color(hex: 0xE88AA6)
    static let red = Color(hex: 0xA3123F)
    static let dot = Color(hex: 0xE0245E)
    static let marker = Color(hex: 0xFFF59A)
    static let pageEdge = Color(hex: 0xB8C3EE)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

extension Font {
    static let pageTitle = Font.system(.title, design: .serif, weight: .bold)
    static let question = Font.system(.title3, design: .serif, weight: .bold)
    static let print = Font.system(.body, design: .serif)
    static let small = Font.system(.subheadline, design: .serif)
    static let note = Font.system(.footnote, design: .serif).italic()
    static func hand(_ size: CGFloat, _ style: Font.TextStyle = .body) -> Font { .custom("BradleyHandITCTT-Bold", size: size, relativeTo: style) }
}

struct GraphPaper: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: 0, through: size.width, by: 22) { lines.addLines([CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height)]) }
            for y in stride(from: 0, through: size.height, by: 22) { lines.addLines([CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y)]) }
            context.stroke(lines, with: .color(Ink.grid), lineWidth: 1)
        }
        .background(Ink.paper)
        .accessibilityHidden(true)
    }
}

/// The wire along the top of the single page.
struct Spiral: View {
    var body: some View {
        Canvas { context, size in
            let count = max(2, Int(size.width / 25)), step = size.width / CGFloat(count)
            for index in 0..<count {
                let x = step * (CGFloat(index) + 0.5) - 4
                context.fill(Path(ellipseIn: CGRect(x: x - 4.5, y: 20, width: 9, height: 9)), with: .color(Ink.desk))
                var wire = Path()
                wire.move(to: CGPoint(x: x, y: 24))
                wire.addLine(to: CGPoint(x: x, y: 7))
                wire.addArc(center: CGPoint(x: x + 4, y: 7), radius: 4, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                wire.addLine(to: CGPoint(x: x + 8, y: 14))
                context.stroke(wire, with: .color(Color(hex: 0xC3CBF5)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        .frame(height: 30)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The binder rings down the middle of the open spread.
struct Rings: View {
    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2
            context.fill(Path(CGRect(x: middle - 1, y: 0, width: 2, height: size.height)), with: .color(Color(hex: 0x8F9CD6)))
            for part in [0.12, 0.17, 0.48, 0.53, 0.84, 0.89] {
                let y = size.height * part
                for x in [middle - 22, middle + 22] {
                    context.fill(Path(ellipseIn: CGRect(x: x - 6, y: y - 6, width: 12, height: 12)), with: .color(Ink.desk))
                }
                var ring = Path()
                ring.move(to: CGPoint(x: middle - 22, y: y))
                ring.addCurve(to: CGPoint(x: middle + 22, y: y), control1: CGPoint(x: middle - 18, y: y - 15), control2: CGPoint(x: middle + 18, y: y - 15))
                context.stroke(ring, with: .color(Color(hex: 0x7D88C9)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                context.stroke(ring, with: .color(Color(hex: 0xDFE4FF)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            }
        }
        .frame(width: 60)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct Rule: View {
    var isHeavy = false
    var body: some View { Rectangle().fill(isHeavy ? Ink.main : Ink.rule).frame(height: isHeavy ? 2 : 1).accessibilityHidden(true) }
}

/// Plain printed words that can be tapped, underlined like a cross-reference.
struct LinkStyle: ButtonStyle {
    var color = Ink.main
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.print)
            .underline()
            .foregroundStyle(color)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}
