import SwiftUI

let phoneSize = CGSize(width: 393, height: 852)

/// The geometry an iPhone 15 hands a view, 59 points top and 34 bottom, drawn as a stand-in because this machine has no simulator.
struct Phone<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) { statusBar }
            .safeAreaInset(edge: .bottom, spacing: 0) { homeIndicator }
    }

    private var statusBar: some View {
        HStack(spacing: 0) {
            Text(verbatim: "9:41")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 54)
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "cellularbars")
                Image(systemName: "wifi")
                Image(systemName: "battery.75")
            }
            .font(.system(size: 14))
        }
        .foregroundColor(.primary)
        .padding(.horizontal, 24)
        .frame(height: 30)
        .padding(.top, 17)
        .padding(.bottom, 12)
        .overlay(Capsule().fill(Color.black).frame(width: 125, height: 37).padding(.top, 11),
                 alignment: .top)
    }

    private var homeIndicator: some View {
        Capsule()
            .fill(Color.primary.opacity(0.85))
            .frame(width: 139, height: 5)
            .frame(height: 34)
    }
}
