import SwiftUI

/// The app's own settings, and what it is made of.
struct SettingsView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage(LampStart.key) private var lampFlickers = false
    @AppStorage(CameraSound.key) private var hasSound = false
    @State private var sound = CameraSound()
    /// How much the app's pictures take on the phone.
    @State private var bytes: Int?
    @State private var purging: [Deletion]?

    var body: some View {
        @Bindable var localization = Localization.shared
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("设置")).scaledFont(20) { .system(size: $0, weight: .bold) }.accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 6)
                row(tr("语言")) {
                    Segments(options: [(.chinese, "中文"), (.english, "English")], selection: $localization.language)     // not translated
                }
                row(tr("外观")) {
                    Segments(options: [(.system, tr("跟随系统")), (.light, tr("浅色")), (.dark, tr("深色"))], selection: $appearance)
                }
                row(tr("开灯闪烁")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Segments(options: [(false, tr("关")), (true, tr("开"))],
                                 selection: reducesMotion ? .constant(false) : $lampFlickers, unavailable: reducesMotion ? [true] : [])
                        if reducesMotion {
                            Text(tr("系统已减弱动态效果")).scaledFont(13) { .system(size: $0) }.foregroundStyle(Color.mute)
                        }
                    }
                }
                row(tr("声音")) {
                    Segments(options: [(false, tr("关")), (true, tr("开"))], selection: $hasSound)
                        .onChange(of: hasSound) { if hasSound { sound.advance() } }
                }
                row(tr("图标")) { IconChoice() }
                row(tr("占用空间")) { storage }
                About().padding(.top, 16)
            }
            .padding(EdgeInsets(top: 22, leading: 22, bottom: 26, trailing: 22))
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topTrailing) {
            RoundKey(icon: "xmark", label: tr("关闭"), size: 32) { dismiss() }.padding(8)
        }
        .foregroundStyle(Color.ink)
        .tint(Color.ink)
        .background { SheetPaper() }
        .presentationDetents([.large])
        .presentationCornerRadius(20)
        .asksToPurge($purging)
        .task(id: room.bin.count) { bytes = await Task.detached { [disk = room.disk] in disk.size() }.value }
    }

    private var storage: some View {
        RowOrColumn(spacing: 12) {
            Text(bytes.map { Int64($0).formatted(.byteCount(style: .file)) } ?? " ").scaledFont(15) { .system(size: $0, weight: .semibold) }
                .frame(maxWidth: .infinity, alignment: .leading)
            if !room.bin.isEmpty {
                Button { purging = room.bin } label: {
                    Text(tr("清空最近删除（\(room.bin.pictureCount) 张）")).scaledFont(14) { .system(size: $0, weight: .semibold) }.padding(.horizontal, 14)
                }
                .buttonStyle(KeyStyle()).fixedSize()
            }
        }
        .frame(minHeight: 44)
    }

    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        LabeledRow(title: title, titleWidth: (chinese: 84, english: 92), titleSize: 15, titleColor: .ink, content: content)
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
        case lens = "AppIcon", loupe = "AppIconLoupe", cassette = "AppIconCassette", carton = "AppIconCarton", night = "AppIconNight"
        /// The one the app comes with, which iOS knows by no name.
        static let main = lens

        var title: String {
            switch self {
            case .lens: tr("镜头图标")
            case .loupe: tr("放大镜图标")
            case .cassette: tr("胶卷图标")
            case .carton: tr("纸盒图标")
            case .night: tr("安全灯图标")
            }
        }
    }

    @State private var current = Icon(rawValue: UIApplication.shared.alternateIconName ?? "") ?? .main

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
                try await UIApplication.shared.setAlternateIconName(icon == .main ? nil : icon.rawValue)
                current = icon
            } catch {}      // iOS keeps the old one, and so does the ring
        }
    }
}

/// What the app does, and the licences of what it uses.
private struct About: View {
    @State private var document: Document?
    @ScaledMetric private var titleWidth = 84.0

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
                Text("Darkbox").scaledFont(16) { .latin($0, heavy: true) }.foregroundStyle(Color.mute)
            }
            .padding(.bottom, 6)
            Text(tr("把数码照片冲成胶片的样子。装一卷去拍，拍完一起冲扫；也可以导入照片，或者把翻拍的负片转成正片。"))
            Text(tr("照片只在这台手机上处理，不会上传。"))
            heading(tr("许可")).padding(.top, 20)
            row(tr("代码"), "[MITNC-1.0](https://github.com/mark-myzhao/darkbox/blob/main/LICENSE)")
            row(tr("胶片数据"), tr("由 Darkbox 改自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)，以 [CC BY-SA 4.0](SPEKTRAFILM_LICENSE.txt) 授权，[改动说明](CHANGELOG.txt)"))
            row(tr("字体"), "Michroma, Silkscreen, ZCOOL QingKe HuangYou, Bricolage Grotesque; SIL OFL 1.1")
        }
        .scaledFont(15) { .system(size: $0) }.lineSpacing(5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            document = Document(file: url.absoluteString)
            return document == nil ? .systemAction : .handled
        })
        .sheet(item: $document) { document in
            ScrollView { Text(document.text).scaledFont(11) { .system(size: $0, design: .monospaced) }.padding() }
                .background(Color.paper)
                .presentationDragIndicator(.visible)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).scaledFont(12) { .system(size: $0, weight: .bold) }.kerning(1.2).foregroundStyle(Color.mute).accessibilityAddTraits(.isHeader)
    }

    /// Links are underlined. One without a site opens a text that ships with the app.
    private func row(_ title: String, _ markdown: String) -> some View {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs where run.link != nil { text[run.range].underlineStyle = .single }
        return VStack(spacing: 12) {
            Rectangle().fill(Color.edge).frame(height: 1)
            RowOrColumn(spacing: 12, alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(Color.mute).frame(width: titleWidth, alignment: .leading)
                Text(text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scaledFont(13) { .system(size: $0) }.lineSpacing(4)
        }
    }
}
