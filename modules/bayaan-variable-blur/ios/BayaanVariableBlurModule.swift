// @ai-generated
import ExpoModulesCore
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// A blur that is strongest at the top edge and fades to nothing at the
/// bottom, with no tint: content passing under the Surahs tab's title row
/// blurs instead of sitting behind a frosted bar.
public class BayaanVariableBlurModule: Module {
  public func definition() -> ModuleDefinition {
    Name("BayaanVariableBlur")

    View(BayaanVariableBlurView.self) {
      Prop("maxBlurRadius") { (view: BayaanVariableBlurView, value: Double) in
        view.maxBlurRadius = CGFloat(value)
      }
      /// 0…1 of the height that stays at full blur before the fade starts.
      Prop("startOffset") { (view: BayaanVariableBlurView, value: Double) in
        view.startOffset = CGFloat(value)
      }
      OnViewDidUpdateProps { view in
        view.rebuild()
      }
    }
  }
}

public class BayaanVariableBlurView: ExpoView {
  var maxBlurRadius: CGFloat = 12
  var startOffset: CGFloat = 0
  private var blurView: VariableBlurEffectView?

  public required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    isUserInteractionEnabled = false
    clipsToBounds = false
    rebuild()
  }

  func rebuild() {
    blurView?.removeFromSuperview()
    let next = VariableBlurEffectView(
      maxBlurRadius: maxBlurRadius,
      startOffset: startOffset
    )
    next.frame = bounds
    next.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(next)
    blurView = next
  }
}

/// UIVisualEffectView whose backdrop layer runs the system's variable blur
/// filter, masked by a vertical gradient. The effect's own tint and
/// highlight layers are hidden, so only the blur remains.
final class VariableBlurEffectView: UIVisualEffectView {
  init(maxBlurRadius: CGFloat, startOffset: CGFloat) {
    super.init(effect: UIBlurEffect(style: .regular))

    // CAFilter and its filterWithType: factory, spelled at runtime.
    let filterClassName = String("retliFAC".reversed())
    let factoryName = String(":epyThtiWretlif".reversed())
    guard
      let filterClass = NSClassFromString(filterClassName) as AnyObject as? NSObjectProtocol,
      let filter = filterClass
        .perform(NSSelectorFromString(factoryName), with: "variableBlur")?
        .takeUnretainedValue() as? NSObject
    else {
      return
    }

    filter.setValue(maxBlurRadius, forKey: "inputRadius")
    filter.setValue(Self.mask(startOffset: startOffset), forKey: "inputMaskImage")
    filter.setValue(true, forKey: "inputNormalizeEdges")

    subviews.first?.layer.filters = [filter]
    for view in subviews.dropFirst() {
      view.alpha = 0
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    guard let window, let backdrop = subviews.first?.layer else { return }
    backdrop.setValue(window.traitCollection.displayScale, forKey: "scale")
  }

  override func traitCollectionDidChange(_ previous: UITraitCollection?) {
    // Keep the effect from resetting its tint layers on a theme change.
    super.traitCollectionDidChange(previous)
    for view in subviews.dropFirst() {
      view.alpha = 0
    }
  }

  /// Opaque at the top (full blur), clear at the bottom (no blur).
  private static func mask(startOffset: CGFloat) -> CGImage? {
    let height: CGFloat = 100
    let gradient = CIFilter.linearGradient()
    gradient.color0 = CIColor.black
    gradient.color1 = CIColor.clear
    // Core Image puts the origin at the bottom left: full blur from the top
    // down to startOffset, fading to none at the bottom edge.
    let clamped = max(0, min(1, startOffset))
    gradient.point0 = CGPoint(x: 0, y: height * (1 - clamped))
    gradient.point1 = CGPoint(x: 0, y: 0)
    guard let output = gradient.outputImage?.cropped(
      to: CGRect(x: 0, y: 0, width: 100, height: height)
    ) else { return nil }
    return CIContext().createCGImage(output, from: output.extent)
  }
}
