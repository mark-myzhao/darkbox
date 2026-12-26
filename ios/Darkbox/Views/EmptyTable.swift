import SwiftUI

/// Shown when there is nothing on the table.
struct EmptyTable: View {
    @Environment(Darkroom.self) private var room
    @Binding var sheet: Sheet?
    var importPictures: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            if let p = room.progress {
                ProgressView().tint(.ink)
                Text(p).font(.system(size: 14)).foregroundStyle(Color.mute)
            } else {
                if room.workspace == .digital {
                    Door(title: "装一卷", action: { sheet = .loadFilm }) { BoxArt() }
                } else {
                    Door(title: "加入底片", action: importPictures) { NegativesArt() }
                }
                if let problem = room.problem {
                    Text(problem).font(.system(size: 13)).foregroundStyle(Color.mute).multilineTextAlignment(.center)
                }
            }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: 4).strokeBorder(Color.ink, style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                .padding(.horizontal, 12).padding(.vertical, 18).allowsHitTesting(false)
        }
    }
}

struct Door<Art: View>: View {
    var title: String
    var action: () -> Void
    @ViewBuilder var art: Art

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                art.frame(width: 126, height: 96).accessibilityHidden(true)
                Text(title).font(.system(size: 19, weight: .bold))
            }
            .padding(.vertical, 18)
            .frame(maxWidth: 200)
        }
        .buttonStyle(KeyStyle(height: 168))
        .frame(maxWidth: 200)
    }
}

struct BoxArt: View {
    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Rectangle().frame(width: 30, height: 6)
                    Rectangle().frame(width: 19, height: 4).opacity(0.55)
                    Spacer()
                    Rectangle().fill(Color(hex: 0xFF5A36)).frame(height: 11).padding(.horizontal, -6).padding(.bottom, -6)
                }
                .padding(6).frame(width: 46)
                Text("36").font(.box(17, extra: true)).foregroundStyle(Sleeve.yellow)
                    .frame(width: 24).frame(maxHeight: .infinity)
                    .background(Color.filmBlack)
            }
            .frame(width: 70, height: 54)
            .background(Sleeve.yellow).clipped()
            .overlay(Rectangle().strokeBorder(Color.filmBlack, lineWidth: 2))
            .rotationEffect(.degrees(-6)).offset(x: -20)
            ZStack {
                Rectangle().fill(Color.filmBlack).frame(width: 11, height: 9).offset(y: -31)
                Rectangle().fill(Color.filmBlack).frame(width: 12, height: 46).offset(x: -18)
                RoundedRectangle(cornerRadius: 4).fill(Sleeve.yellow)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.filmBlack, lineWidth: 2))
                    .frame(width: 32, height: 54)
                Rectangle().fill(Color.filmBlack).frame(width: 18, height: 4).offset(y: -8)
                Rectangle().fill(Color.filmBlack.opacity(0.55)).frame(width: 12, height: 3).offset(x: -3, y: 0)
            }
            .rotationEffect(.degrees(8)).offset(x: 36, y: 4)
        }
        .foregroundStyle(Color.filmBlack)
    }
}

struct NegativesArt: View {
    var body: some View {
        ZStack {
            ForEach(0..<2) { i in
                HStack(spacing: 4) {
                    ForEach(0..<3) { _ in Rectangle().fill(Color(hex: 0xF2A05A)).frame(width: 30, height: 21) }
                }
                .padding(.vertical, 9).padding(.horizontal, 5)
                .background(Color(hex: 0x8A4A1F))
                .overlay(alignment: .top) { holes.padding(.top, 3) }
                .overlay(alignment: .bottom) { holes.padding(.bottom, 3) }
                .overlay(Rectangle().strokeBorder(Color.filmBlack, lineWidth: 2))
                .rotationEffect(.degrees(i == 0 ? -8 : 5)).offset(x: i == 0 ? -4 : 5, y: i == 0 ? -20 : 20)
            }
        }
    }
    private var holes: some View {
        HStack(spacing: 6) { ForEach(0..<9) { _ in RoundedRectangle(cornerRadius: 1).fill(.white).frame(width: 5, height: 4) } }
    }
}
