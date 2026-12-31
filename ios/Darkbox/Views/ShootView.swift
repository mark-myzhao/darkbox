import AVFoundation
import PhotosUI
import SwiftUI

/// The back of a camera. What is taken is only seen as a negative until the whole roll is developed.
struct ShootView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Environment(\.scenePhase) private var phase
    @Binding var sheet: Sheet?
    @State private var camera = Camera()
    @State private var blink = false
    @State private var confirming = false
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
                if let problem = room.problem {
                    Text(problem).font(.system(size: 13)).foregroundStyle(Color.mute).multilineTextAlignment(.center)
                }
            }
            .padding(EdgeInsets(top: 10, leading: 10, bottom: 8, trailing: 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: needsCamera(roll)) {
                if needsCamera(roll) { await camera.start() } else { camera.stop() }
            }
            .onDisappear { camera.stop() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification)) { _ in
                Task { await camera.restartIfStopped() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.interruptionEndedNotification)) { _ in
                Task { await camera.restartIfStopped() }
            }
            .onChange(of: picks) { load(picks) }
            .confirmationDialog("这卷还剩 \(roll.format.capacity - roll.shots.count) 张没拍，现在冲扫就不能再拍了。",
                                isPresented: $confirming, titleVisibility: .visible) {
                Button("现在冲扫") { develop() }
            }
        }
    }

    private func needsCamera(_ roll: Roll) -> Bool { phase == .active && !roll.isFull && !room.isBusy }

    private func top(_ roll: Roll) -> some View {
        HStack {
            Button { sheet = .rolls } label: {
                HStack(spacing: 8) {
                    Text(roll.name).font(.box(16, .extraBold)).foregroundStyle(Color.filmBlack)
                    Text(roll.format.rawValue).font(.latin(11, heavy: true)).foregroundStyle(sleeve)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color(hex: 0x1C1A16), in: RoundedRectangle(cornerRadius: 2))
                }
                .padding(.horizontal, 11).frame(height: 32)
                .background(Board(color: sleeve))
                .machined(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(ShutterStyle())
            .disabled(room.isBusy)
            .accessibilityLabel("当前这一卷：\(roll.name)。换一卷或装新卷")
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
            .accessibilityLabel("已拍 \(roll.shots.count) 张，共 \(roll.format.capacity) 张")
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
                    CameraPreview(session: camera.session, magnification: 1 / (scale ?? 1)) { camera.focus(at: $0) }
                        .opacity(roll.isFull ? 0.25 : 1)
                    Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1.5).frame(width: 22).allowsHitTesting(false)
                    if scale != nil { lensKey(roll) }
                case .denied:
                    VStack(spacing: 12) {
                        Text("没有相机权限").font(.system(size: 15, weight: .medium))
                        Link("去设置里打开", destination: URL(string: UIApplication.openSettingsURLString)!)
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(sleeve)
                    }.foregroundStyle(Color.cream)
                case .unavailable:
                    PhotosPicker(selection: $picks, maxSelectionCount: max(1, roll.format.capacity - roll.shots.count), matching: .images) {
                        VStack(spacing: 10) {
                            Image(systemName: "camera").font(.system(size: 34)).foregroundStyle(.white.opacity(0.35))
                            Text("没有相机，从相册里选").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.cream)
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

    /// Shows the focal length. A tap changes the lens.
    private func lensKey(_ roll: Roll) -> some View {
        Button { room.setLens(Lens.next(after: roll.lens)) } label: {
            Text("\(roll.lens)mm").font(.latin(13, heavy: true)).foregroundStyle(Color.filmBlack)
                .padding(.horizontal, 9).frame(height: 26)
                .background(LinearGradient.ivory.opacity(0.94), in: Capsule())
                .padding(10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sensoryFeedback(.selection, trigger: roll.lens)
        .accessibilityLabel("焦距 \(roll.lens) 毫米")
        .accessibilityHint("换下一个焦距")
    }

    private func bottom(_ roll: Roll) -> some View {
        HStack {
            LastShot(frame: roll.shots.last.flatMap { room.exposedFrame($0, on: roll) }) { room.startViewing() }
                .disabled(room.isBusy || camera.isTaking)
            Spacer()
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
            .accessibilityLabel("快门")
            Spacer()
            Button { roll.isFull ? develop() : (confirming = true) } label: {
                Text("冲扫").font(.system(size: 16, weight: .bold)).foregroundStyle(roll.isFull ? Color.filmBlack : .cream)
                    .frame(width: 74, height: 44)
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
        .padding(.horizontal, 4)
    }

    private func shoot() {
        guard let roll = room.roll else { return }
        let scale = camera.scale(focalLength: roll.lens, format: roll.format)
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        blink = true
        camera.take { data in
            guard let data else {
                room.problem = "这一张没拍成，再按一次快门"
                return
            }
            withAnimation { room.addShot(data, to: roll.id, scale: scale) }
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
        guard !items.isEmpty, let id = room.roll?.id else { return }
        picks = []
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) { room.addShot(data, to: id) }
            }
        }
    }
}

struct ShutterStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).opacity(enabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A small lit window with the latest negative. It leads to the viewing table.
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
                    Image(decorative: negative, scale: 3).resizable().scaledToFit().padding(4)
                        .id(frame?.id)
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                } else if frame == nil {
                    Image(systemName: "square.grid.2x2").font(.system(size: 18, weight: .medium)).foregroundStyle(Color.filmBlack.opacity(0.6))
                }
            }
            .frame(width: 74, height: 56)
            .animation(.easeInOut(duration: 0.35), value: negative == nil ? nil : frame?.id)
            .machined(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(ShutterStyle())
        .accessibilityLabel("观片台")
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

private extension View {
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
