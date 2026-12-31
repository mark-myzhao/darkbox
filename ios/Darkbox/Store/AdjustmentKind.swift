import CoreGraphics

/// The settings a negative can be adjusted with, one tile each.
enum AdjustmentKind: CaseIterable, Identifiable {
    case exposure, contrast, warmth, tint, saturation, calibrate
    var id: Self { self }

    var title: String {
        switch self {
        case .exposure: tr("曝光")
        case .contrast: tr("反差")
        case .warmth: tr("冷暖")
        case .tint: tr("绿品")
        case .saturation: tr("饱和")
        case .calibrate: tr("校色")
        }
    }

    /// The slider's value. Calibration has eyedroppers instead.
    var key: WritableKeyPath<Adjustments, Double>? {
        switch self {
        case .exposure: \.exposure
        case .contrast: \.contrast
        case .warmth: \.warmth
        case .tint: \.tint
        case .saturation: \.saturation
        case .calibrate: nil
        }
    }

    /// The same picture with this setting turned far down and far up. For calibration: the negative and the print.
    func previewJobs(_ job: RenderJob) -> (low: RenderJob, high: RenderJob) {
        var low = job, high = job
        if let key {
            let amount = self == .exposure ? 60.0 : 80
            low.frame.adjustments[keyPath: key] = -amount
            high.frame.adjustments[keyPath: key] = amount
        } else {
            low.time = Timeline.negative
        }
        return (low, high)
    }
}

struct AdjustmentPreview {
    var low: CGImage
    var high: CGImage
}
