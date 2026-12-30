import SwiftUI

/// The outer C encloses the S. The trailing lowercase letters complete the launch lettering.
enum CampuSyncLettering {
    static let monogramBounds = CGRect(x: 10, y: 10, width: 108, height: 108)
    static let fullBounds = CGRect(x: 14, y: 14, width: 252, height: 107)

    static let initial: CGPath = {
        let path = CGMutablePath()
        path.move(to: .init(x: 89, y: 21))
        path.addCurve(to: .init(x: 64, y: 14), control1: .init(x: 82, y: 16), control2: .init(x: 74, y: 14))
        path.addCurve(to: .init(x: 14, y: 65), control1: .init(x: 35, y: 14), control2: .init(x: 14, y: 37))
        path.addCurve(to: .init(x: 61, y: 114), control1: .init(x: 14, y: 94), control2: .init(x: 34, y: 114))
        path.addCurve(to: .init(x: 81, y: 110), control1: .init(x: 69, y: 114), control2: .init(x: 75, y: 113))
        path.addCurve(to: .init(x: 48, y: 97), control1: .init(x: 68, y: 109), control2: .init(x: 57, y: 104))
        path.addCurve(to: .init(x: 31, y: 65), control1: .init(x: 37, y: 90), control2: .init(x: 31, y: 79))
        path.addCurve(to: .init(x: 63, y: 31), control1: .init(x: 31, y: 45), control2: .init(x: 45, y: 31))
        path.addCurve(to: .init(x: 77, y: 34), control1: .init(x: 69, y: 31), control2: .init(x: 74, y: 32))
        path.addLine(to: .init(x: 89, y: 21))
        path.closeSubpath()
        return path
    }()

    static let s: CGPath = {
        let path = CGMutablePath()
        path.move(to: .init(x: 114, y: 44))
        path.addCurve(to: .init(x: 90, y: 35), control1: .init(x: 107, y: 38), control2: .init(x: 99, y: 35))
        path.addCurve(to: .init(x: 63, y: 55), control1: .init(x: 75, y: 35), control2: .init(x: 63, y: 43))
        path.addCurve(to: .init(x: 82, y: 75), control1: .init(x: 63, y: 65), control2: .init(x: 69, y: 70))
        path.addCurve(to: .init(x: 93, y: 83), control1: .init(x: 89, y: 77), control2: .init(x: 93, y: 79))
        path.addCurve(to: .init(x: 83, y: 90), control1: .init(x: 93, y: 87), control2: .init(x: 89, y: 90))
        path.addCurve(to: .init(x: 64, y: 82), control1: .init(x: 76, y: 90), control2: .init(x: 70, y: 87))
        path.addLine(to: .init(x: 54, y: 93))
        path.addCurve(to: .init(x: 83, y: 105), control1: .init(x: 62, y: 101), control2: .init(x: 72, y: 105))
        path.addCurve(to: .init(x: 111, y: 83), control1: .init(x: 100, y: 105), control2: .init(x: 111, y: 96))
        path.addCurve(to: .init(x: 92, y: 62), control1: .init(x: 111, y: 72), control2: .init(x: 104, y: 66))
        path.addCurve(to: .init(x: 80, y: 54), control1: .init(x: 84, y: 59), control2: .init(x: 80, y: 57))
        path.addCurve(to: .init(x: 89, y: 48), control1: .init(x: 80, y: 51), control2: .init(x: 84, y: 48))
        path.addCurve(to: .init(x: 104, y: 55), control1: .init(x: 95, y: 48), control2: .init(x: 100, y: 51))
        path.addLine(to: .init(x: 114, y: 44))
        path.closeSubpath()
        return path
    }()

    static let sync: CGPath = {
        let path = CGMutablePath()
        path.addPath(s)

        path.move(to: .init(x: 110, y: 56))
        path.addLine(to: .init(x: 127, y: 56))
        path.addLine(to: .init(x: 137, y: 83))
        path.addLine(to: .init(x: 146, y: 56))
        path.addLine(to: .init(x: 162, y: 56))
        path.addLine(to: .init(x: 144, y: 101))
        path.addCurve(to: .init(x: 126, y: 121), control1: .init(x: 140, y: 112), control2: .init(x: 135, y: 118))
        path.addLine(to: .init(x: 114, y: 113))
        path.addCurve(to: .init(x: 130, y: 98), control1: .init(x: 123, y: 110), control2: .init(x: 127, y: 105))
        path.addLine(to: .init(x: 110, y: 56))
        path.closeSubpath()

        path.move(to: .init(x: 167, y: 56))
        path.addLine(to: .init(x: 182, y: 56))
        path.addLine(to: .init(x: 182, y: 62))
        path.addCurve(to: .init(x: 198, y: 55), control1: .init(x: 186, y: 57), control2: .init(x: 191, y: 55))
        path.addCurve(to: .init(x: 215, y: 76), control1: .init(x: 209, y: 55), control2: .init(x: 215, y: 62))
        path.addLine(to: .init(x: 215, y: 99))
        path.addLine(to: .init(x: 199, y: 99))
        path.addLine(to: .init(x: 199, y: 77))
        path.addCurve(to: .init(x: 192, y: 68), control1: .init(x: 199, y: 71), control2: .init(x: 197, y: 68))
        path.addCurve(to: .init(x: 183, y: 80), control1: .init(x: 186, y: 68), control2: .init(x: 183, y: 73))
        path.addLine(to: .init(x: 183, y: 99))
        path.addLine(to: .init(x: 167, y: 99))
        path.addLine(to: .init(x: 167, y: 56))
        path.closeSubpath()

        path.move(to: .init(x: 266, y: 64))
        path.addLine(to: .init(x: 256, y: 73))
        path.addCurve(to: .init(x: 245, y: 68), control1: .init(x: 253, y: 70), control2: .init(x: 250, y: 68))
        path.addCurve(to: .init(x: 235, y: 78), control1: .init(x: 239, y: 68), control2: .init(x: 235, y: 72))
        path.addCurve(to: .init(x: 245, y: 88), control1: .init(x: 235, y: 84), control2: .init(x: 239, y: 88))
        path.addCurve(to: .init(x: 256, y: 83), control1: .init(x: 249, y: 88), control2: .init(x: 253, y: 86))
        path.addLine(to: .init(x: 265, y: 92))
        path.addCurve(to: .init(x: 245, y: 100), control1: .init(x: 260, y: 97), control2: .init(x: 253, y: 100))
        path.addCurve(to: .init(x: 219, y: 78), control1: .init(x: 230, y: 100), control2: .init(x: 219, y: 91))
        path.addCurve(to: .init(x: 245, y: 54), control1: .init(x: 219, y: 64), control2: .init(x: 230, y: 54))
        path.addCurve(to: .init(x: 266, y: 63), control1: .init(x: 254, y: 54), control2: .init(x: 261, y: 57))
        path.addLine(to: .init(x: 266, y: 64))
        path.closeSubpath()
        return path
    }()
}

struct CampuSyncMark: View {
    enum Variant { case monogram, launch }

    var variant: Variant = .monogram
    var initial = BrandTheme.application.ink
    var sync = BrandTheme.application.accent

    var body: some View {
        let bounds = variant == .launch ? CampuSyncLettering.fullBounds : CampuSyncLettering.monogramBounds
        let syncPath = variant == .launch ? CampuSyncLettering.sync : CampuSyncLettering.s
        Canvas { context, size in
            let scale = min(size.width / bounds.width, size.height / bounds.height)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.midX, y: -bounds.midY)
            context.fill(Path(CampuSyncLettering.initial), with: .color(initial))
            context.fill(Path(syncPath), with: .color(sync))
        }
        .aspectRatio(bounds.width / bounds.height, contentMode: .fit)
        .accessibilityHidden(variant == .monogram)
    }
}
