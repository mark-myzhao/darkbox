import SwiftUI
import UIKit

/// What a roll has on the viewing table besides its pictures: its pack, its label, how many pictures there are, and the key for
/// everything else one can do with it.
final class RollHead: UIView {
    private(set) var group: TableLayout.Group
    var onTap: () -> Void = {}
    private let pack = UIImageView()
    private var label: TapeLabel?
    private var labelText: LabelText?
    private let count = UILabel()
    private let key = UIButton(type: .system)
    private let row = RowElement()

    init(_ group: TableLayout.Group, tilt: Double) {
        self.group = group
        super.init(frame: .zero)
        pack.image = Self.picture(of: group.roll)
        count.textAlignment = .right
        count.isAccessibilityElement = false
        var look = UIButton.Configuration.plain()
        look.image = UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold))
        look.baseForegroundColor = UIColor(hex: 0x17150F)
        look.contentInsets = .zero
        look.background.backgroundColor = UIColor(hex: 0xFBFAF5)
        look.background.cornerRadius = 16
        look.background.backgroundInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
        look.background.strokeColor = UIColor(white: 0, alpha: 0.16)
        look.background.strokeWidth = 0.5
        key.configuration = look
        key.showsMenuAsPrimaryAction = true
        key.accessibilityLabel = tr("\(group.roll.title)，更多")
        row.isAccessibilityElement = true
        row.onActivate = { [weak self] in self?.onTap() }
        for part in [row, pack, count, key] { addSubview(part) }
        show(group, tilt: tilt, menu: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Only the key takes touches. Those on the row are the table's.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view?.isDescendant(of: key) ?? false ? view : nil
    }

    func show(_ group: TableLayout.Group, tilt: Double, menu: UIMenu?) {
        self.group = group
        frame = CGRect(x: 0, y: group.y, width: TableLayout.width, height: group.style == .row ? TableLayout.rowHeight : TableLayout.sheetHeader)
        let place = PackPlace.onTable(group.roll.format, style: group.style), isPrints = group.style == .prints
        pack.isHidden = isPrints
        pack.frame = place.frame
        key.menu = menu
        key.isHidden = menu == nil
        key.frame = CGRect(x: 345, y: 8, width: 48, height: 48)       // the table is scaled down on a small phone
        let end: CGFloat = menu == nil ? 384 : 340
        count.attributedText = countText
        count.isHidden = isPrints
        let countWidth = count.intrinsicContentSize.width.rounded(.up)
        count.frame = CGRect(x: end - countWidth, y: group.style == .row ? 13 : 22, width: countWidth, height: 20)
        putLabel(at: isPrints ? CGPoint(x: 12, y: 27.5) : CGPoint(x: place.filmX + 7, y: group.style == .row ? 23.5 : 32.5),
                 until: isPrints ? 388 : count.frame.minX - 8, tilt: tilt)
        row.frame = CGRect(x: 0, y: 0, width: key.isHidden ? bounds.width : key.frame.minX, height: bounds.height)
        row.accessibilityLabel = spokenText
        let opens = !isPrints && group.daysLeft == nil
        row.accessibilityTraits = opens ? .button : .header
        row.accessibilityValue = !opens ? nil : group.style == .sheet ? tr("已铺开") : tr("已收起")
    }

    private func putLabel(at point: CGPoint, until end: CGFloat, tilt: Double) {
        let roll = group.roll, text = LabelText(name: roll.title, note: roll.note, date: group.date, tilt: tilt, maxWidth: end - point.x)
        if text == labelText {
            label?.center = point
            return
        }
        labelText = text
        label?.removeFromSuperview()
        let new = TapeLabel(name: roll.title, note: roll.note, date: group.date, head: roll.film.map { UIColor(Sleeve.color($0)) } ?? UIColor(hex: 0x9A968C),
                            tilt: tilt, maxWidth: text.maxWidth)
        UIView.performWithoutAnimation {
            new.center = label?.center ?? point
            addSubview(new)
        }
        new.center = point
        label = new
    }

    /// What a label was drawn for.
    private struct LabelText: Equatable {
        var name: String, note: String?, date: Date?, tilt: Double, maxWidth: CGFloat
    }

    private var countText: NSAttributedString {
        let text = NSMutableAttributedString()
        if group.circled > 0, group.daysLeft == nil {
            text.append(NSAttributedString(attachment: NSTextAttachment(image: CircleMark.icon)))
            text.append(NSAttributedString(string: " \(group.circled)   ", attributes: [.foregroundColor: UIColor(hex: 0xB8291A)]))
        }
        text.append(NSAttributedString(string: stateText, attributes: [.foregroundColor: UIColor(hex: 0x0E0E0E).withAlphaComponent(0.6)]))
        text.addAttribute(.font, value: UIFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold), range: NSRange(location: 0, length: text.length))
        return text
    }

    private var stateText: String {
        if let days = group.daysLeft { return tr("还有 \(days) 天") }
        return group.roll.isDeveloped ? tr("\(group.count) 张") : tr("待冲扫")
    }

    private var spokenText: String {
        let date = group.date?.formatted(.dateTime.year().month(.wide).day().locale(Localization.shared.language.locale))
        let circled = group.circled > 0 ? tr("圈了 \(group.circled) 张") : nil
        return [group.roll.title, group.roll.note, date, group.style == .prints ? nil : stateText, circled].compactMap { $0 }.joined(separator: "，")
    }

    // MARK: The pack

    private static var pictures: [String: UIImage] = [:]

    /// The pack as it is drawn beside the strip, in the size of a row. Packs of the same film look alike.
    private static func picture(of roll: Roll) -> UIImage? {
        let key = (roll.film ?? roll.title) + roll.format.rawValue
        if let known = pictures[key] { return known }
        let size = PackPlace.onTable(roll.format, style: .row).frame.width
        let drawing = ImageRenderer(content: PackPicture(roll: roll, scale: size / PackPlace.side))
        drawing.scale = 3
        pictures[key] = drawing.uiImage
        return pictures[key]
    }
}

/// Stands for the row when it is used without touch.
private final class RowElement: UIView {
    var onActivate: () -> Void = {}
    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }
}
