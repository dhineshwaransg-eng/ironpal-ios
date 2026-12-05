import SwiftUI
import Observation

/// The active colour theme. Views read `Theme.accent` etc. inside `body`, so Observation re-renders exactly the
/// views that use a colour when the theme changes. Set from `AppStore` (settings.theme), never directly by views.
@Observable
final class ThemeManager {
    static let shared = ThemeManager()
    var id: String = "violet"
}

/// Same five palettes as the web app (web/src/lib/theme.ts): tinted near-black inks + one brand colour.
enum Theme {
    struct Palette: Identifiable {
        let id: String
        let name: String
        let ink: [Color]      // 950 (deepest) … 500
        let brand: [Color]    // 600 (pressed), 500 (buttons), 400, 300, 200
    }

    static let palettes: [Palette] = [
        .init(id: "crimson", name: "Crimson",
              ink: hex(["070708", "0c0c0e", "111114", "17171b", "212126", "2e2e35", "3f3f48"]),
              brand: hex(["c8102e", "e5243b", "ff4d5e", "ff8590", "ffc2c8"])),
        .init(id: "ocean", name: "Ocean",
              ink: hex(["060a12", "0a1019", "0e1622", "131d2c", "1b283c", "27364e", "374a68"]),
              brand: hex(["1a55d6", "2a6df4", "5c9bff", "8fbaff", "c6dcff"])),
        .init(id: "emerald", name: "Emerald",
              ink: hex(["060908", "0a0e0c", "0f1412", "141a17", "1d2622", "29342f", "394840"]),
              brand: hex(["08733f", "0c8f51", "2fc27c", "6fdda6", "b9f0d4"])),
        .init(id: "violet", name: "Violet",
              ink: hex(["08070c", "0d0c12", "121118", "18171f", "22212c", "2f2e3c", "413f52"]),
              brand: hex(["6a3bd2", "7f4ff0", "a07cff", "c0a8ff", "e0d4ff"])),
        .init(id: "ember", name: "Ember",
              ink: hex(["090706", "0e0c0b", "131110", "1a1715", "25211e", "332e2a", "463f3a"]),
              brand: hex(["b33a08", "d44a0d", "ff7a33", "ffa66e", "ffd3b8"])),
    ]

    /// theme colour as hex, for widgets and Live Activities (they can't read the app's palette)
    static var accentHex: String {
        ["crimson": "e5243b", "ocean": "2a6df4", "emerald": "0c8f51", "violet": "7f4ff0", "ember": "d44a0d"][ThemeManager.shared.id] ?? "7f4ff0"
    }

    static var palette: Palette {
        let id = ThemeManager.shared.id
        return palettes.first { $0.id == id } ?? palettes[3]
    }

    // surfaces
    static var bg: Color { palette.ink[1] }
    static var card: Color { palette.ink[3] }
    static var card2: Color { palette.ink[4] }
    static var line: Color { palette.ink[5] }
    // brand
    static var accent: Color { palette.brand[1] }
    static var accentStrong: Color { palette.brand[0] }
    static var accentSoft: Color { palette.brand[2] }
    static var accentFaint: Color { palette.brand[1].opacity(0.18) }
    // meaning (fixed across themes so red/amber/green always mean the same thing)
    static let good = Color(red: 0.2, green: 0.8, blue: 0.45)
    static let warn = Color(red: 1.0, green: 0.7, blue: 0.2)
    static let bad = Color(red: 0.95, green: 0.3, blue: 0.3)
    static let water = Color(red: 0.25, green: 0.7, blue: 1.0)
    /// neutral second series for charts (target lines, previous period)
    static let neutral = Color(white: 0.55)

    static func recoveryColor(_ pct: Int) -> Color { pct < 40 ? bad : pct < 80 ? warn : good }

    private static func hex(_ list: [String]) -> [Color] {
        list.map { h in
            let v = UInt64(h, radix: 16) ?? 0
            return Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
        }
    }
}

/// Theme swatches (Profile → Appearance).
struct ThemePicker: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Theme.palettes) { p in
                let on = store.data.settings.theme == p.id
                Button {
                    Haptics.tap()
                    store.change("Theme: \(p.name)", silent: true) { $0.settings.theme = p.id }
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            Circle().fill(p.ink[3])
                            Circle().fill(p.brand[1]).padding(9)
                            if on { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) }
                        }
                        .frame(width: 46, height: 46)
                        .overlay(Circle().strokeBorder(on ? p.brand[2] : Color.white.opacity(0.12), lineWidth: on ? 2.5 : 1))
                        Text(p.name).font(.caption2.weight(on ? .bold : .regular)).foregroundStyle(on ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(p.name) theme\(on ? ", selected" : "")")
            }
        }
        .padding(.vertical, 6)
    }
}

extension View {
    /// Lists and forms on the theme's background instead of the system grey.
    func themedList() -> some View {
        scrollContentBackground(.hidden).background(Theme.bg)
    }
    /// Full-screen scroll pages (cards on the theme background).
    func themedScreen() -> some View {
        background(Theme.bg.ignoresSafeArea())
    }
}

extension View {
    /// Inline navigation title only when given (embedded screens leave the parent's title alone).
    @ViewBuilder func titleIf(_ t: String?) -> some View {
        if let t { navigationTitle(t).navigationBarTitleDisplayMode(.inline) } else { self }
    }
}

/// Present a SwiftUI view above whatever is on screen (sheets included). Used when Claude's reply arrives.
enum TopPresenter {
    @MainActor static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        return top
    }
    @MainActor static func present<V: View>(_ view: V) {
        let host = UIHostingController(rootView: view.tint(Theme.accent).preferredColorScheme(.dark))
        host.overrideUserInterfaceStyle = .dark
        topController()?.present(host, animated: true)
    }
    @MainActor static func dismissTop() { topController()?.dismiss(animated: true) }
}
