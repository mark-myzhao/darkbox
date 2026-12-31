import SwiftUI

/// The app's own settings, and what it is made of.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    var body: some View {
        @Bindable var localization = Localization.shared
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("设置")).font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 6)
                row(tr("语言")) {
                    Segments(options: [(.chinese, "中文"), (.english, "English")], selection: $localization.language)     // not translated
                }
                row(tr("外观")) {
                    Segments(options: [(.system, tr("跟随系统")), (.light, tr("浅色")), (.dark, tr("深色"))], selection: $appearance)
                }
                row(tr("图标")) { IconChoice() }
                About().padding(.top, 14)
            }
            .padding(EdgeInsets(top: 22, leading: 22, bottom: 26, trailing: 22))
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.mute)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(8)
            .accessibilityLabel(tr("关闭"))
        }
        .foregroundStyle(Color.ink)
        .tint(Color.ink)
        .background { SheetPaper() }
        .presentationDetents([.large])
        .presentationCornerRadius(20)
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.mute).lineLimit(1).fixedSize()
                .frame(width: Localization.shared.language == .chinese ? 44 : 84, alignment: .leading)
            control()
        }
    }
}

enum Appearance: String {
    case system, light, dark
    static let key = "appearance"

    /// Set on the window, because a sheet that is open does not follow `preferredColorScheme` back to the system's.
    @MainActor func apply() {
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

/// The icons on the Home Screen to choose from.
private struct IconChoice: View {
    /// The raw values are the names in the asset catalog. With `Preview` added, they name small pictures of the icons.
    private enum Icon: String, CaseIterable {
        case standard = "AppIcon", carton = "AppIconCarton", night = "AppIconNight", mono = "AppIconMono", cassette = "AppIconCassette"

        var title: String {
            switch self {
            case .standard: tr("暗盒图标")
            case .carton: tr("纸盒图标")
            case .night: tr("黑色纸盒图标")
            case .mono: tr("白色纸盒图标")
            case .cassette: tr("暗盒筒图标")
            }
        }
    }

    @State private var current = Icon(rawValue: UIApplication.shared.alternateIconName ?? "") ?? .standard

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Icon.allCases, id: \.self) { icon in
                Button { choose(icon) } label: {
                    Image(icon.rawValue + "Preview").resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.edge, lineWidth: 1))
                        .overlay { ChoiceRing(isOn: icon == current, radius: 10) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(icon.title)
                .accessibilityAddTraits(icon == current ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: 270, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choose(_ icon: Icon) {
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(icon == .standard ? nil : icon.rawValue)
                current = icon
            } catch {}      // iOS keeps the old one, and so does the ring
        }
    }
}

/// What the app does, and the licences of what it uses.
private struct About: View {
    @State private var document: Document?

    /// A text that ships with the app.
    private struct Document: Identifiable {
        var id: String
        var text: String

        init?(file: String) {
            guard let url = Bundle.main.url(forResource: file, withExtension: nil),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            (id, self.text) = (file, text)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading(tr("关于"))
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("暗盒").font(.display(34))        // not translated
                Text("Darkbox").font(.latin(16, heavy: true)).foregroundStyle(Color.mute)
            }
            .padding(.bottom, 6)
            Text(tr("把数码照片冲成胶片的样子。装一卷去拍，拍完一起冲扫；也可以导入照片，或者把翻拍的负片转成正片。"))
            Text(tr("照片只在这台手机上处理，不会上传。"))
            heading(tr("许可")).padding(.top, 14)
            row(tr("代码"), "[MITNC-1.0](https://github.com/mark-myzhao/darkbox/blob/main/LICENSE)")
            row(tr("胶片数据"), tr("由 Darkbox 改自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)，以 [CC BY-SA 4.0](SPEKTRAFILM_LICENSE.txt) 授权，[改动说明](CHANGELOG.txt)"))
            row(tr("字体"), "Michroma, Silkscreen, ZCOOL QingKe HuangYou, Bricolage Grotesque; SIL OFL 1.1")
        }
        .font(.system(size: 15)).lineSpacing(5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            document = Document(file: url.absoluteString)
            return document == nil ? .systemAction : .handled
        })
        .sheet(item: $document) { document in
            ScrollView { Text(document.text).font(.system(size: 11, design: .monospaced)).padding() }
                .background(Color.paper)
                .presentationDragIndicator(.visible)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.mute)
    }

    /// Links are underlined. One without a site opens a text that ships with the app.
    private func row(_ title: String, _ markdown: String) -> some View {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.link != nil { text[run.range].underlineStyle = .single }
        return VStack(spacing: 10) {
            Rectangle().fill(Color.edge).frame(height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).foregroundStyle(Color.mute).frame(width: 72, alignment: .leading)
                Text(text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 13)).lineSpacing(4)
        }
    }
}
