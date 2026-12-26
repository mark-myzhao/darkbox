import AVFoundation
import PhotosUI
import SwiftUI

/// The back of a camera. What is taken stays hidden until the whole roll is developed.
struct ShootView: View {
    @Environment(Darkroom.self) private var room
    @Environment(\.sleeve) private var sleeve
    @Environment(\.scenePhase) private var phase
    @State private var camera = Camera()
    @State private var blink = false
    @State private var wheel = 0.0
    @State private var confirming = false
    @State private var picks: [PhotosPickerItem] = []

    var body: some View {
        if let roll = room.roll {
            VStack(spacing: 14) {
                Spacer(minLength: 0)
                VStack(spacing: 14) {
                    top(roll)
                    finder(roll)
                    bottom(roll)
                }
                .padding(14)
                .background(Leather())
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.filmBlack, lineWidth: 2))
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.filmBlack).offset(y: 6))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 16)
                Text(note(roll)).font(.system(size: 13)).foregroundStyle(Color.mute).multilineTextAlignment(.center).frame(minHeight: 36)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: needsCamera(roll)) {
                if needsCamera(roll) { await camera.start() } else { camera.stop() }
            }
            .onDisappear { camera.stop() }
            .onChange(of: picks) { load(picks) }
            .confirmationDialog("这卷还剩 \(roll.format.capacity - roll.shots.count) 张没拍，现在冲扫就不能再拍了。",
                                isPresented: $confirming, titleVisibility: .visible) {
                Button("现在冲扫") { develop() }
            }
        }
    }

    private func needsCamera(_ roll: Roll) -> Bool { phase == .active && !roll.isFull && !room.isBusy }

    private func note(_ roll: Roll) -> String {
        if let p = room.problem { return p }
        if room.isDeveloping { return "冲扫的时候别关掉暗盒" }
        if roll.isFull { return "拍完了，送去冲扫吧" }
        return "冲扫之前看不到照片。没拍完可以先离开，卷会留着。"
    }

    private func top(_ roll: Roll) -> some View {
        HStack {
            HStack(spacing: 8) {
                Text(roll.name).font(.box(15, extra: true)).foregroundStyle(Color.filmBlack)
                Text(roll.format.rawValue).font(.latin(11, heavy: true)).foregroundStyle(sleeve)
                    .padding(.horizontal, 5).padding(.vertical, 2).background(Color.filmBlack, in: RoundedRectangle(cornerRadius: 3))
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(sleeve, in: RoundedRectangle(cornerRadius: 3))
            .padding(3).background(Color(hex: 0x3A3A38), in: RoundedRectangle(cornerRadius: 5))
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%02d", roll.shots.count)).font(.latin(22, heavy: true)).contentTransition(.numericText())
                Text("/ \(roll.format.capacity)").font(.latin(13, heavy: true))
            }
            .monospacedDigit().foregroundStyle(Color.filmBlack)
            .padding(.horizontal, 13).frame(height: 36)
            .background(roll.isFull ? sleeve : .cream, in: Capsule())
            .overlay(Capsule().strokeBorder(Color(hex: 0x8A887E), lineWidth: 3))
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
                Text(room.progress ?? "").font(room.isDeveloping ? .display(32) : .system(size: 20, weight: .bold)).foregroundStyle(Color.cream).monospacedDigit()
            } else {
                switch camera.state {
                case .running:
                    CameraPreview(session: camera.session) { camera.focus(at: $0) }.opacity(roll.isFull ? 0.25 : 1)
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
                RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.4), lineWidth: 1.5).padding(16).allowsHitTesting(false)
            }
            Color.filmBlack.opacity(blink ? 1 : 0).allowsHitTesting(false)
        }
        .aspectRatio(a, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0x3A3A38), lineWidth: 3))
        .frame(maxWidth: .infinity)
    }

    private func bottom(_ roll: Roll) -> some View {
        HStack {
            WindWheel(turn: wheel).frame(width: 74, height: 30)
            Spacer()
            Button(action: shoot) {
                ZStack {
                    Circle().fill(Color.cream)
                    Circle().fill(sleeve).padding(8).overlay(Circle().strokeBorder(Color.filmBlack, lineWidth: 3).padding(7))
                }
                .frame(width: 74, height: 74)
            }
            .buttonStyle(ShutterStyle())
            .disabled(camera.state != .running || camera.isTaking || roll.isFull || room.isBusy)
            .accessibilityLabel("快门")
            Spacer()
            Button { roll.isFull ? develop() : (confirming = true) } label: {
                Text("冲扫").font(.display(22)).foregroundStyle(Color.filmBlack).frame(width: 74, height: 44)
                    .background(roll.isFull ? sleeve : .cream, in: RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(ShutterStyle())
            .disabled(roll.shots.isEmpty || room.isBusy || camera.isTaking)
        }
        .padding(.horizontal, 4)
    }

    private func shoot() {
        guard let id = room.roll?.id else { return }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        blink = true
        camera.take { data in
            guard let data else {
                room.problem = "这一张没拍成，再按一次快门"
                return
            }
            withAnimation { room.addShot(data, to: id) }
            withAnimation(.easeInOut(duration: 0.35)) { wheel += 1 }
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

struct WindWheel: View, Animatable {
    var turn: Double
    var animatableData: Double { get { turn } set { turn = newValue } }
    var body: some View {
        Canvas { c, s in
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(hex: 0x242422)))
            let shift = turn.truncatingRemainder(dividingBy: 1) * 24
            for x in stride(from: -24.0, to: s.width, by: 6) {
                c.fill(Path(CGRect(x: x + shift, y: 0, width: 3, height: s.height)), with: .color(Color(hex: 0x4A4A46)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.filmBlack, lineWidth: 2))
        .accessibilityHidden(true)
    }
}

/// The grain of the camera's covering.
struct Leather: View {
    var body: some View {
        Canvas { c, s in
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(hex: 0x1D1D1B)))
            var dots = Path()
            for (row, y) in stride(from: 0.0, to: s.height, by: 4).enumerated() {
                for x in stride(from: row % 2 == 0 ? 0.0 : 2.5, to: s.width, by: 5) {
                    dots.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
                }
            }
            c.fill(dots, with: .color(.white.opacity(0.07)))
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    var session: AVCaptureSession
    var onFocus: (CGPoint) -> Void

    final class View: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onFocus: ((CGPoint) -> Void)?
        @objc func tapped(_ g: UITapGestureRecognizer) {
            onFocus?(preview.captureDevicePointConverted(fromLayerPoint: g.location(in: self)))
        }
    }

    func makeUIView(context: Context) -> View {
        let v = View()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        v.onFocus = onFocus
        v.addGestureRecognizer(UITapGestureRecognizer(target: v, action: #selector(View.tapped)))
        return v
    }
    func updateUIView(_ v: View, context: Context) { v.onFocus = onFocus }
}
