import AppKit
import SwiftUI
import VoteFirst

/// A Mac with a mouse draws legacy scrollers, which reserve a gutter a phone does not, so a shot comes out inset.
UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")


/// Renders the sample's views to PNG files with no screen, hosting each in an offscreen window until its lists have arrived.
@MainActor
func shoot(_ name: String, appearance: NSAppearance.Name, size: CGSize, seconds: TimeInterval,
           scale: CGFloat = 1, view: some View) {
    NSApplication.shared.appearance = NSAppearance(named: appearance)

    let hosting = NSHostingView(rootView: AnyView(view.frame(width: size.width, height: size.height)))
    hosting.frame = CGRect(origin: .zero, size: size)

    let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless],
                          backing: .buffered, defer: false)
    window.contentView = hosting
    window.orderFrontRegardless()

    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }

    reportModel(name)

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: rep) else {
        print("could not make a bitmap for \(name)")
        return
    }

    // cacheDisplay comes back empty for SwiftUI, so the layer is rendered instead, flipped because a layer's origin is the top left.
    context.cgContext.translateBy(x: 0, y: size.height * scale)
    context.cgContext.scaleBy(x: scale, y: -scale)
    hosting.layer?.render(in: context.cgContext)

    guard let png = rep.representation(using: .png, properties: [:]) else {
        print("could not encode \(name)")
        return
    }

    let url = URL(fileURLWithPath: output).appendingPathComponent("\(name).png")
    try? png.write(to: url)
    print("wrote \(name).png \(png.count) bytes")
    window.orderOut(nil)
}

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let key = ProcessInfo.processInfo.environment["VOTEFIRST_KEY"] ?? "vf_pk_31e91b2c1e89d7510461e004f4cb8fe9"
let hostURL = URL(string: ProcessInfo.processInfo.environment["VOTEFIRST_HOST"] ?? "http://localhost:18080")!

NSApplication.shared.setActivationPolicy(.accessory)

MainActor.assumeIsolated {
    VoteFirst.start(project: "demo-product", key: key, host: hostURL)
    VoteFirst.config.supportEmail = "support@example.com"
    VoteFirst.config.termsURL = URL(string: "https://example.com/terms")

    let size = CGSize(width: 880, height: 900)
    shoot("01-feedback-dark", appearance: .darkAqua, size: size, seconds: 5,
          view: VoteFirst.FeedbackView().inline)
    shoot("02-feedback-light", appearance: .aqua, size: size, seconds: 3,
          view: VoteFirst.FeedbackView().inline)
    shoot("03-roadmap-dark", appearance: .darkAqua, size: size, seconds: 4,
          view: VoteFirst.RoadmapView().inline)
    shoot("04-changelog-dark", appearance: .darkAqua, size: size, seconds: 3,
          view: VoteFirst.ChangelogView().inline)
    shoot("08-release-dark", appearance: .darkAqua, size: size, seconds: 3,
          view: ReleaseProbe())
    shoot("05-detail-dark", appearance: .darkAqua, size: size, seconds: 4,
          view: VoteFirst.FeatureDetailView(id: 21519))
    shoot("06-submit-dark", appearance: .darkAqua, size: CGSize(width: 520, height: 640), seconds: 2,
          view: VoteFirst.SubmitView())
    shoot("07-in-navigation", appearance: .darkAqua, size: size, seconds: 4,
          view: VoteFirst.FeedbackView())

    shoot("p1-board-dark", appearance: .darkAqua, size: phoneSize, seconds: 4, scale: 3,
          view: Phone { VoteFirst.FeedbackView() })
    shoot("p2-board-light", appearance: .aqua, size: phoneSize, seconds: 3, scale: 3,
          view: Phone { VoteFirst.FeedbackView() })
    shoot("p3-roadmap-dark", appearance: .darkAqua, size: phoneSize, seconds: 3, scale: 3,
          view: Phone { VoteFirst.RoadmapView() })
    shoot("p4-detail-dark", appearance: .darkAqua, size: phoneSize, seconds: 4, scale: 3,
          view: Phone { VoteFirst.FeatureDetailView(id: 21519) })
    shoot("p5-changelog-dark", appearance: .darkAqua, size: phoneSize, seconds: 3, scale: 3,
          view: Phone { VoteFirst.ChangelogView() })
    shoot("p6-submit-dark", appearance: .darkAqua, size: phoneSize, seconds: 2, scale: 3,
          view: Phone { VoteFirst.SubmitView() })
    shoot("p8-settings-dark", appearance: .darkAqua, size: phoneSize, seconds: 3, scale: 3,
          view: Phone { SettingsProbe() })
    shoot("p7-small-board-dark", appearance: .darkAqua, size: CGSize(width: 320, height: 568),
          seconds: 3, scale: 3, view: VoteFirst.FeedbackView())
}
exit(0)
