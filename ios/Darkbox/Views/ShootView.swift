import AVFoundation
import PhotosUI
import SwiftUI

/// The back of a camera. What is taken is not seen until the roll is full or developed.
struct ShootView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Environment(\.scenePhase) private var phase
    @Binding var sheet: Sheet?
    @State private var camera = Camera()
    @AppStorage("focusScreen") private var focusScreen = FocusScreen.auto
    @State private var blink = false
    @State private var confirming = false
    @State private var picks: [PhotosPickerItem] = []

    var body: some View {
        if let roll = room.roll {
            VStack(spacing: 8) {
                VStack(spacing: 14) {
                    top(roll)
                    finder(roll).frame(maxHeight: .infinity)
                    if camera.hasFocusRing { FocusRing(camera: camera).disabled(roll.isFull || room.isBusy) }
                    bottom(roll)
                }
                .padding(14)
                .background { CameraBody() }
                if let problem = room.problem {
                    Text(problem).scaledFont(13) { .system(size: $0) }.foregroundStyle(Color.mute).multilineTextAlignment(.center)
                }
            }
            .padding(EdgeInsets(top: 10, leading: 10, bottom: 8, trailing: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: needsCamera(roll)) {
                if needsCamera(roll) { await camera.start() } else { camera.stop() }
            }
            .onChange(of: focusScreen, initial: true) { camera.isRingWanted = focusScreen != .auto }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.subjectAreaDidChangeNotification)) { _ in
                Task { camera.subjectChanged() }
            }
            .onDisappear { camera.stop() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification)) { _ in
                Task { await camera.restartIfStopped() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.interruptionEndedNotification)) { _ in
                Task { await camera.restartIfStopped() }
            }
            .onChange(of: picks) { load(picks) }
            .confirmationDialog(tr("这卷还剩 \(roll.format.capacity - roll.shots.count) 张没拍，现在冲扫就不能再拍了。"),
                                isPresented: $confirming, titleVisibility: .visible) {
                Button(tr("现在冲扫")) { develop() }
                Button(tr("取消"), role: .cancel) {}
            }
        }
    }

    private func needsCamera(_ roll: Roll) -> Bool { phase == .active && !roll.isFull && !room.isBusy }

    private func top(_ roll: Roll) -> some View {
        HStack {
            Button { room.leaveCamera() } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.cream)
                    .frame(width: 34, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(ShutterStyle())
            .disabled(room.isBusy || camera.isTaking)
            .padding(.vertical, -6).padding(.leading, -8)       // easy to hit without making the row higher
            .accessibilityLabel(tr("放下相机"))
            Button { sheet = .rolls } label: {
                HStack(spacing: 8) {
                    Text(roll.title).font(.box(16, .extraBold)).foregroundStyle(Color.filmBlack)
                    Text(roll.format.rawValue).font(.latin(11, heavy: true)).foregroundStyle(sleeve)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color(hex: 0x1C1A16), in: RoundedRectangle(cornerRadius: 2))
                }
                .padding(.horizontal, 11).frame(height: 32)
                .background(Board(color: sleeve))
                .machined(RoundedRectangle(cornerRadius: 6))
                .tallerTouchArea(6)
            }
            .buttonStyle(ShutterStyle())
            .disabled(room.isBusy)
            .accessibilityLabel(tr("当前这一卷：\(roll.title)。换一卷或装新卷"))
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%02d", roll.shots.count)).font(.latin(20, heavy: true)).contentTransition(.numericText())
                Text("/ \(roll.format.capacity)").font(.latin(13, heavy: true))
            }
            .monospacedDigit().foregroundStyle(Color.filmBlack)
            .padding(.horizontal, 11).frame(height: 32)
            .background(LinearGradient.ivory.shadow(.inner(color: .black.opacity(0.35), radius: 2, y: 2)))
            .machined(RoundedRectangle(cornerRadius: 6))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("已拍 \(roll.shots.count) 张，共 \(roll.format.capacity) 张"))
        }
    }

    private func finder(_ roll: Roll) -> some View {
        let a = roll.format == .f120 ? 1.0 : 2.0 / 3
        return ZStack {
            Color(hex: 0x070707)
            if room.isBusy {
                RadialGradient(colors: [Color.warn.opacity(0.42), .clear], center: .center, startRadius: 0, endRadius: 220)
                Text(room.progress ?? "").font(.system(size: room.isDeveloping ? 28 : 20, weight: .bold)).foregroundStyle(Color.cream).monospacedDigit()
            } else {
                switch camera.state {
                case .running:
                    // Enlarged so that the finder shows exactly what the picture keeps.
                    let scale = camera.scale(focalLength: roll.lens, format: roll.format)
                    livePicture(magnification: 1 / (scale ?? 1))
                        .overlay { compensationLight(roll.compensation ?? 0) }
                        .opacity(roll.isFull ? 0.25 : 1)
                    if !camera.hasFocusRing {
                        Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1.5).frame(width: 22).allowsHitTesting(false)
                    }
                    if scale != nil { lensKey(roll) }
                    if camera.canFocusByHand { focusKey }
                case .denied:
                    VStack(spacing: 12) {
                        Text(tr("没有相机权限")).font(.system(size: 15, weight: .medium))
                        Link(tr("去设置里打开"), destination: URL(string: UIApplication.openSettingsURLString)!)
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(sleeve)
                    }.foregroundStyle(Color.cream)
                case .unavailable:
                    PhotosPicker(selection: $picks, maxSelectionCount: max(1, roll.format.capacity - roll.shots.count), matching: .images) {
                        VStack(spacing: 10) {
                            Image(systemName: "camera").font(.system(size: 34)).foregroundStyle(.white.opacity(0.35))
                            Text(tr("没有相机，从相册里选")).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.cream)
                        }
                    }
                    .disabled(roll.isFull)
                case .idle: EmptyView()
                }
            }
            Color.filmBlack.opacity(blink ? 1 : 0).allowsHitTesting(false)
        }
        .aspectRatio(a, contentMode: .fit)
        .machined(RoundedRectangle(cornerRadius: 7))
        .frame(maxWidth: .infinity)
    }

    /// The system's preview, or the app's own drawing when it has to show prisms.
    @ViewBuilder private func livePicture(magnification: Double) -> some View {
        if camera.hasFocusRing, let renderer = room.renderer {
            FocusFinder(camera: camera, renderer: renderer, screen: focusScreen, magnification: magnification)
        } else {
            CameraPreview(session: camera.session, magnification: magnification) { camera.focus(at: $0) }
        }
    }

    /// Makes the finder as much brighter or darker as the picture will be. On screen, twice the light is not twice the value.
    @ViewBuilder private func compensationLight(_ stops: Double) -> some View {
        let factor = pow(2, stops / 2.2)
        if stops > 0 {
            Color.white.opacity(factor - 1).blendMode(.overlay).allowsHitTesting(false)     // white in this mode doubles
        } else if stops < 0 {
            Color.black.opacity(1 - factor).allowsHitTesting(false)
        }
    }

    /// Shows the focal length. A tap changes the lens.
    private func lensKey(_ roll: Roll) -> some View {
        Button { room.setLens(Lens.next(after: roll.lens)) } label: {
            FinderLabel(text: "\(roll.lens)mm", font: .latin(13, heavy: true))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sensoryFeedback(.selection, trigger: roll.lens)
        .accessibilityLabel(tr("焦距 \(roll.lens) 毫米"))
        .accessibilityHint(tr("换下一个焦距"))
    }

    /// Shows how the lens is focused. A tap changes the focusing screen.
    private var focusKey: some View {
        Button { focusScreen = focusScreen.next } label: { FinderLabel(text: focusScreen.name, font: .system(size: 13, weight: .bold)) }
            .buttonStyle(.plain)
            .disabled(camera.isTaking)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .sensoryFeedback(.selection, trigger: focusScreen)
            .accessibilityLabel(tr("对焦方式：\(focusScreen.name)"))
            .accessibilityHint(tr("换下一种"))
    }

    private func bottom(_ roll: Roll) -> some View {
        HStack(spacing: 8) {
            ExposureWheel(stops: Binding { roll.compensation ?? 0 } set: { room.setCompensation($0) })
                .disabled(room.isBusy || roll.isFull)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: shoot) {
                ZStack {
                    Circle().fill(AngularGradient(colors: [0xF6F3EA, 0xA9A69B, 0xF1EEE4, 0x8D8A80, 0xF6F3EA].map { Color(hex: $0) },
                                                  center: .center, angle: .degrees(120)))
                    Circle().fill(Color(hex: 0x0E0E0C)).padding(12)
                    Circle().fill(sleeve).padding(14)
                    Circle().fill(RadialGradient(colors: [.white.opacity(0.24), .clear], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 24)).padding(14)
                }
                .frame(width: 74, height: 74)
                .shadow(color: .black.opacity(0.6), radius: 3, y: 3)
            }
            .buttonStyle(ShutterStyle())
            .disabled(camera.state != .running || camera.isTaking || roll.isFull || room.isBusy)
            .accessibilityLabel(tr("快门"))
            HStack(spacing: 6) {
                LastShot(frame: roll.isFull ? room.exposedFrames(on: roll).last : nil) { room.startViewing() }
                    .disabled(room.isBusy || camera.isTaking)
                developKey(roll)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func developKey(_ roll: Roll) -> some View {
        Button { roll.isFull ? develop() : (confirming = true) } label: {
            Text(tr("冲扫")).font(.system(size: 16, weight: .bold)).foregroundStyle(roll.isFull ? Color.filmBlack : .cream)
                .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 6)
                .frame(width: 70, height: 44)
                .background {
                    if roll.isFull {
                        Board(color: sleeve)
                    } else {
                        LinearGradient(colors: [Color(hex: 0x3A3935), Color(hex: 0x2A2926)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .machined(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(ShutterStyle())
        .disabled(roll.shots.isEmpty || room.isBusy || camera.isTaking)
    }

    private func shoot() {
        guard let roll = room.roll else { return }
        let scale = camera.scale(focalLength: roll.lens, format: roll.format)
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        blink = true
        camera.take { data in
            guard let data else {
                room.problem = tr("这一张没拍成，再按一次快门")
                return
            }
            withAnimation { room.addShot(data, to: roll.id, scale: scale, compensation: roll.compensation) }
            if room.problem == nil, let count = room.roll?.shots.count { AccessibilityNotification.Announcement(tr("已拍 \(count) 张")).post() }
        }
        Task { try? await Task.sleep(for: .milliseconds(110)); withAnimation(.easeOut(duration: 0.12)) { blink = false } }
    }

    private func develop() {
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            await room.develop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func load(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty, let roll = room.roll else { return }
        picks = []
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) { room.addShot(data, to: roll.id, compensation: roll.compensation) }
            }
        }
    }
}

private struct FinderLabel: View {
    var text: String
    var font: Font

    var body: some View {
        Text(text).font(font).foregroundStyle(Color.filmBlack)
            .padding(.horizontal, 9).frame(height: 26)
            .background(LinearGradient.ivory.opacity(0.94), in: Capsule())
            .padding(10).contentShape(Rectangle())
    }
}

struct ShutterStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).opacity(enabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A knurled wheel for exposure compensation, with a window that shows its setting. A drag turns it, a tap on either
/// half moves it by one setting. A tap on the window sets it back.
private struct ExposureWheel: View {
    @Binding var stops: Double
    /// How far the wheel is turned, in points.
    @State private var turn = 0.0
    @State private var start = 0.0
    @GestureState private var isDragging = false
    private static let settings = [-1, -0.7, -0.3, 0, 0.3, 0.7, 1]
    private static let spacing = 16.0

    var body: some View {
        HStack(spacing: 6) {
            Button { stops = 0 } label: {
                Text(text).font(.latin(13, heavy: true)).monospacedDigit().foregroundStyle(Color.filmBlack)
                    .frame(width: 46, height: 30)
                    .background(LinearGradient.ivory.shadow(.inner(color: .black.opacity(0.35), radius: 2, y: 2)))
                    .machined(RoundedRectangle(cornerRadius: 6))
                    .padding(.vertical, 7).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Ridges(turn: turn).frame(height: 30).frame(maxWidth: 74)
                .machined(RoundedRectangle(cornerRadius: 4))
                .padding(.vertical, 7)
                .overlay {
                    HStack(spacing: 0) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { step(-1) }
                        Color.clear.contentShape(Rectangle()).onTapGesture { step(1) }
                    }
                }
                .gesture(DragGesture(minimumDistance: 6)        // a tap may slip a little
                    .onChanged { drag in
                        let most = Self.turn(for: 1)
                        turn = min(most, max(-most, start + drag.translation.width))
                        let new = Self.settings[Int((turn / Self.spacing).rounded()) + 3]
                        if new != stops { stops = new }
                    }
                    .updating($isDragging) { _, dragging, _ in dragging = true })
        }
        .onChange(of: stops, initial: true) { if !isDragging { settle() } }
        .onChange(of: isDragging) { if !isDragging { settle() } }       // also when the system cancels the drag
        .sensoryFeedback(.selection, trigger: stops)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("曝光补偿"))
        .accessibilityValue(text)
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    private func step(_ offset: Int) {
        let next = Self.index(of: stops) + offset
        if Self.settings.indices.contains(next) { stops = Self.settings[next] }
    }

    private func settle() {
        start = Self.turn(for: stops)
        withAnimation(.snappy(duration: 0.15)) { turn = start }
    }

    private var text: String { stops == 0 ? "±0" : (stops > 0 ? "+" : "−") + abs(stops).formatted(.number.locale(Locale(identifier: "en_US"))) }

    private static func index(of stops: Double) -> Int { settings.firstIndex(of: stops) ?? 3 }
    private static func turn(for stops: Double) -> Double { Double(index(of: stops) - 3) * spacing }
}

/// The knurling of a wheel or a ring.
struct Ridges: View, Animatable {
    var turn: Double
    var animatableData: Double { get { turn } set { turn = newValue } }

    var body: some View {
        Canvas { c, s in
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(hex: 0x242422)))
            let shift = turn.truncatingRemainder(dividingBy: 6)
            for x in stride(from: -6.0, to: s.width + 6, by: 6) {
                c.fill(Path(CGRect(x: x + shift, y: 0, width: 3, height: s.height)), with: .color(Color(hex: 0x4A4A46)))
            }
        }
        .overlay(LinearGradient(colors: [.black.opacity(0.6), .white.opacity(0.12), .black.opacity(0.6)], startPoint: .leading, endPoint: .trailing))
    }
}

/// A small lit window with the last negative, once the roll is full. It leads to the viewing table.
private struct LastShot: View {
    @Environment(Darkroom.self) private var room
    var frame: Frame?
    var action: () -> Void

    var body: some View {
        let negative = frame.flatMap { room.previews.thumbnails[$0.id] }
        Button(action: action) {
            ZStack {
                LinearGradient.lamp
                if let negative {
                    Image(decorative: negative, scale: 3).resizable().scaledToFit().padding(3)
                        .id(frame?.id)
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                } else if frame == nil {
                    Image(systemName: "square.grid.2x2").font(.system(size: 18, weight: .medium)).foregroundStyle(Color.filmBlack.opacity(0.6))
                }
            }
            .frame(width: 46, height: 44)
            .animation(.easeInOut(duration: 0.35), value: negative == nil ? nil : frame?.id)
            .machined(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(ShutterStyle())
        .accessibilityLabel(tr("观片台"))
        .task(id: frame?.id) {
            if let frame, room.previews.thumbnails[frame.id] == nil { room.previews.refreshThumbnail(of: frame) }
        }
    }
}

/// The camera's leatherette body.
struct CameraBody: View {
    private let shape = RoundedRectangle(cornerRadius: 16)
    var body: some View {
        LinearGradient(colors: [Color(hex: 0x302F2B), Color(hex: 0x1C1B19), Color(hex: 0x151412)], startPoint: .top, endPoint: .bottom)
            .overlay { Grain(strength: 1) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
            .shadow(color: .black.opacity(0.45), radius: 14, y: 12)
    }
}

extension View {
    /// Set into the camera body: a dark gap, and a rim that catches the light below.
    func machined<S: InsettableShape>(_ shape: S) -> some View {
        clipShape(shape)
            .background { shape.inset(by: -1).fill(.black).shadow(color: .white.opacity(0.18), radius: 0, y: 1) }
    }
}

/// The live picture, filling the view and enlarged around its centre.
struct CameraPreview: UIViewRepresentable {
    var session: AVCaptureSession
    var magnification: Double
    var onFocus: (CGPoint) -> Void

    final class View: UIView {
        let preview = AVCaptureVideoPreviewLayer()
        var onFocus: ((CGPoint) -> Void)?
        var magnification = 1.0 { didSet { if magnification != oldValue { place() } } }

        init(session: AVCaptureSession) {
            super.init(frame: .zero)
            preview.session = session
            preview.videoGravity = .resizeAspectFill
            layer.addSublayer(preview)
            clipsToBounds = true
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            place()
            CATransaction.commit()
        }

        private func place() {
            preview.bounds = bounds
            preview.position = CGPoint(x: bounds.midX, y: bounds.midY)
            preview.setAffineTransform(CGAffineTransform(scaleX: magnification, y: magnification))
        }

        @objc private func tapped(_ g: UITapGestureRecognizer) {
            onFocus?(preview.captureDevicePointConverted(fromLayerPoint: preview.convert(g.location(in: self), from: layer)))
        }
    }

    func makeUIView(context: Context) -> View { View(session: session) }
    func updateUIView(_ v: View, context: Context) {
        v.onFocus = onFocus
        v.magnification = magnification
    }
}
