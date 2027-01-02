import AVFoundation
import PhotosUI
import SwiftUI

/// The back of a camera. What is taken is not seen until the roll is full or developed.
struct ShootView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Binding var sheet: Sheet?
    @State private var camera = Camera()
    /// How often the shutter was pressed.
    @State private var presses = 0
    @State private var confirming = false
    @State private var rewind: Rewind?
    /// The roll that is shown being loaded.
    @State private var loading: UUID?
    /// Ends with what the finder shows while a roll is loaded or developed. Cancelled, it ends at once.
    @State private var scene: Task<Void, Never>?
    @State private var sound = CameraSound()
    @State private var picks: [PhotosPickerItem] = []

    var body: some View {
        if let roll = room.roll {
            VStack(spacing: 8) {
                VStack(spacing: 14) {
                    top(roll)
                    finder(roll).frame(maxHeight: .infinity)
                    bottom(roll)
                }
                .padding(14)
                .background { CameraBody() }
                .environment(\.colorScheme, .dark)      // a black camera in both themes
                if let problem = room.problem {
                    Text(problem).scaledFont(13) { .system(size: $0) }.foregroundStyle(Color.mute).multilineTextAlignment(.center)
                }
            }
            .padding(EdgeInsets(top: 10, leading: 10, bottom: 8, trailing: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: needsCamera(roll)) {
                if needsCamera(roll) { await camera.start() } else { camera.stop() }
            }
            .onDisappear { camera.stop() }
            .onChange(of: room.loadedRoll, initial: true) { if room.loadedRoll == roll.id { showLoading(of: roll) } }
            .onChange(of: phase) { if phase == .background { scene?.cancel() } }        // developing waits for nothing unseen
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
            RoundKey(icon: "chevron.left", label: tr("放下相机"), size: 30) { room.leaveCamera() }
                .disabled(room.isBusy || camera.isTaking)
                .padding(EdgeInsets(top: -6, leading: -13, bottom: -6, trailing: -4))       // easy to hit without taking more room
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
                ZStack { counter(roll) }        // while it changes, both numbers are there
                Text("/ \(roll.format.capacity)").font(.latin(13, heavy: true))
            }
            .monospacedDigit().foregroundStyle(Color.filmBlack)
            .padding(.horizontal, 11).frame(height: 32)
            .readoutWindow()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("已拍 \(roll.shots.count) 张，共 \(roll.format.capacity) 张"))
        }
    }

    /// How many pictures are taken, like a drum with numbers on it. While the film is rewound it runs down to zero.
    @ViewBuilder private func counter(_ roll: Roll) -> some View {
        if let rewind {
            TimelineView(.animation) { counterNumber(rewind.framesLeft(at: $0.date)) }
        } else {
            let count = room.isDeveloping ? 0 : roll.shots.count
            counterNumber(count).id(count)
                .transition(.asymmetric(insertion: .move(edge: .top), removal: .move(edge: .bottom)))
        }
    }

    private func counterNumber(_ count: Int) -> some View {
        Text(String(format: "%02d", count)).font(.latin(20, heavy: true)).frame(height: 32)     // as high as its window
    }

    private func finder(_ roll: Roll) -> some View {
        let a = roll.format == .f120 ? 1.0 : 2.0 / 3
        return ZStack {
            Color(hex: 0x070707)
            if room.isBusy {
                RadialGradient(colors: [Color.warn.opacity(0.42), .clear], center: .center, startRadius: 0, endRadius: 220)
                if room.isDeveloping {
                    DevelopingRoll(roll: roll, rewind: rewind, negatives: reducesMotion ? [] : room.finishedNegatives, progress: room.progress ?? "")
                        .contentShape(Rectangle())
                        .onTapGesture { scene?.cancel() }
                } else {
                    Text(room.progress ?? "").font(.system(size: 20, weight: .bold)).foregroundStyle(Color.cream).monospacedDigit()
                }
            } else {
                switch camera.state {
                case .running:
                    // Enlarged so that the finder shows exactly what the picture keeps.
                    let scale = camera.scale(focalLength: roll.lens, format: roll.format)
                    CameraPreview(session: camera.session, magnification: 1 / (scale ?? 1)) { camera.focus(at: $0) }
                        .overlay { compensationLight(roll.compensation ?? 0) }
                        .opacity(roll.isFull ? 0.25 : 1)
                    Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1.5).frame(width: 22).allowsHitTesting(false)
                    if scale != nil { lensKey(roll) }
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
            if loading == roll.id {
                LoadingRoll(roll: roll).transition(.move(edge: .bottom)).onTapGesture { scene?.cancel() }
            }
            ShutterCurtain(presses: presses)
        }
        .aspectRatio(a, contentMode: .fit)
        .machined(RoundedRectangle(cornerRadius: 7))
        .frame(maxWidth: .infinity)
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
            Text("\(roll.lens)mm").font(.latin(13, heavy: true)).foregroundStyle(Color.filmBlack)
                .padding(.horizontal, 9).frame(height: 26)
                .readoutWindow()
                .padding(10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sensoryFeedback(.selection, trigger: roll.lens)
        .accessibilityLabel(tr("焦距 \(roll.lens) 毫米"))
        .accessibilityHint(tr("换下一个焦距"))
    }

    private func bottom(_ roll: Roll) -> some View {
        HStack(spacing: 8) {
            ExposureWheel(stops: Binding { roll.compensation ?? 0 } set: { room.setCompensation($0) })
                .disabled(room.isBusy || roll.isFull)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: shoot) {
                Image("Shutter").resizable()
                    .overlay {
                        // The button is rendered white and takes the colour of the film, a little dulled.
                        Circle().fill(sleeve).overlay { Circle().fill(Color(hex: 0xA3977C).opacity(0.14)) }
                            .scaleEffect(0.745).blendMode(.multiply)
                    }
                    .compositingGroup()
                    .frame(width: 72, height: 72)
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 3)
            }
            .buttonStyle(ShutterStyle())
            .disabled(camera.state != .running || camera.isTaking || roll.isFull || room.isBusy)
            .accessibilityLabel(tr("快门"))
            developKey(roll)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func developKey(_ roll: Roll) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return Button { roll.isFull ? develop() : (confirming = true) } label: {
            Text(tr("冲扫")).font(.system(size: 16, weight: .bold)).foregroundStyle(roll.isFull ? Color.filmBlack : .cream)
                .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 6)
                .frame(width: 84, height: 44)
                .background { if roll.isFull { Board(color: sleeve) } else { LinearGradient.key } }
                .clipShape(shape)
                .raised(shape)
        }
        .buttonStyle(ShutterStyle())
        .disabled(roll.shots.isEmpty || room.isBusy || camera.isTaking)
    }

    private func shoot() {
        guard let roll = room.roll else { return }
        let scale = camera.scale(focalLength: roll.lens, format: roll.format)
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        presses += 1
        if loading != nil { scene?.cancel() }
        camera.take { data in
            guard let data else {
                room.problem = tr("这一张没拍成，再按一次快门")
                return
            }
            withAnimation(reducesMotion ? nil : Animation.easeOut(duration: 0.3).delay(0.1)) {
                room.addShot(data, to: roll.id, scale: scale, compensation: roll.compensation)
            }
            if room.problem == nil, let count = room.roll?.shots.count {
                sound.advance()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                AccessibilityNotification.Announcement(tr("已拍 \(count) 张")).post()
            }
        }
    }

    private func develop() {
        UIApplication.shared.isIdleTimerDisabled = true
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        if !reducesMotion, let count = room.roll?.shots.count { startRewind(frames: count) }
        Task {
            await room.develop {
                await scene?.value
                guard !reducesMotion, UIApplication.shared.applicationState != .background else { return }
                scene = Task { try? await Task.sleep(for: .seconds(0.8)) }      // time to see the last negatives
                await scene?.value
            }
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    /// The camera works all the while, and using it ends the scene.
    private func showLoading(of roll: Roll) {
        room.loadedRoll = nil
        guard !reducesMotion else { return }
        loading = roll.id
        scene = Task {
            try? await Task.sleep(for: .seconds(LoadingRoll.duration))
            guard loading == roll.id else { return }        // another roll was loaded meanwhile
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.easeIn(duration: 0.26)) { loading = nil }        // the curtain opens
        }
    }

    private func startRewind(frames: Int) {
        let duration = Rewind.duration(frames: frames)
        sound.rewind(duration: duration)        // first, because it takes a moment to make
        rewind = Rewind(frames: frames)
        scene = Task {
            do { try await Task.sleep(for: .seconds(duration + 0.16)) } catch { sound.stop() }      // it was skipped
            rewind = nil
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

struct ShutterStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).opacity(enabled ? 1 : 0.45)
            .animation(.key(isPressed: configuration.isPressed), value: configuration.isPressed)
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
                    .readoutWindow()
                    .padding(.vertical, 7).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Wheel(turn: turn).frame(height: 30).frame(maxWidth: 74)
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
                        let place = Self.place(start + drag.translation.width)
                        turn = Self.caught(place)
                        set(to: place)
                    }
                    .onEnded { set(to: Self.place(start + $0.predictedEndTranslation.width)) }        // thrown, it runs on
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
        withAnimation(.snappy(duration: 0.3)) { turn = start }
    }

    private func set(to place: Double) {
        let new = Self.settings[Int((place / Self.spacing).rounded()) + 3]
        if new != stops { stops = new }
    }

    /// Not beyond the last settings.
    private static func place(_ turn: Double) -> Double { min(3 * spacing, max(-3 * spacing, turn)) }

    /// Where the wheel stands while the finger is at `place`: every setting holds it a little, and then it jumps on.
    private static func caught(_ place: Double) -> Double {
        let steps = place / spacing, nearest = steps.rounded(), off = steps - nearest
        return (nearest + 4 * off * off * off) * spacing
    }

    private var text: String { stops == 0 ? "±0" : (stops > 0 ? "+" : "−") + abs(stops).formatted(.number.locale(Locale(identifier: "en_US"))) }

    private static func index(of stops: Double) -> Int { settings.firstIndex(of: stops) ?? 3 }
    private static func turn(for stops: Double) -> Double { Double(index(of: stops) - 3) * spacing }
}

/// A black thumb wheel with fine teeth, seen from its edge: they get narrower and darker where it turns away.
private struct Wheel: View, Animatable {
    /// How far the front has moved, in points.
    var turn: Double
    var animatableData: Double { get { turn } set { turn = newValue } }
    private static let teeth = 44
    /// The slot shows the wheel up to this angle on both sides.
    private static let widest = 1.15

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x0B0B0C)))
            let radius = size.width / 2 / sin(Self.widest), pitch = 2 * Double.pi / Double(Self.teeth)
            for tooth in 0..<Self.teeth {
                let angle = remainder(Double(tooth) * pitch + turn / radius, 2 * .pi)
                guard abs(angle) < Self.widest + pitch else { continue }
                let left = size.width / 2 + radius * sin(angle - 0.32 * pitch), right = size.width / 2 + radius * sin(angle + 0.32 * pitch)
                let light = 0.1 + 0.24 * pow(max(0, cos(angle + 0.15)), 3)
                context.fill(Path(CGRect(x: left, y: 0, width: right - left, height: size.height)), with: .color(Color(white: light)))
                context.fill(Path(CGRect(x: left, y: 0, width: 0.5, height: size.height)), with: .color(Color(white: light + 0.14)))
            }
        }
        .overlay {
            LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .clear, location: 0.15),
                                   .init(color: .clear, location: 0.85), .init(color: .black.opacity(0.5), location: 1)], startPoint: .top, endPoint: .bottom)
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

private extension View {
    /// A window in the camera that shows a setting.
    func readoutWindow() -> some View {
        background(LinearGradient.ivory.shadow(.inner(color: .black.opacity(0.35), radius: 2, y: 2)))
            .machined(RoundedRectangle(cornerRadius: 6))
    }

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
