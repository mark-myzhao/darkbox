/// How the finder shows focus. With `auto` the camera focuses by itself, with the others the user turns a focus ring.
enum FocusScreen: String {
    case auto, split, prism

    var next: FocusScreen {
        switch self {
        case .auto: .split
        case .split: .prism
        case .prism: .auto
        }
    }
}
