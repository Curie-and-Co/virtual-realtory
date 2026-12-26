import SwiftUI

struct MainButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(scheme == .dark ? Color.black : .white)
            .background(Color.accentColor.opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct SideButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(minWidth: 64, minHeight: 54)
            .padding(.horizontal, 6)
            .foregroundStyle(enabled ? Color.primary : .secondary)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == MainButtonStyle {
    static var main: MainButtonStyle { MainButtonStyle() }
}

extension ButtonStyle where Self == SideButtonStyle {
    static var side: SideButtonStyle { SideButtonStyle() }
}

struct PhotoCount: View {
    let count: Int

    var body: some View {
        Label(count == 1 ? "1 photo" : "\(count) photos", systemImage: "camera.fill")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
    }
}
