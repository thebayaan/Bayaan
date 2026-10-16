import ExpoModulesCore
import UIKit

// @ai — RotationStage: keeps the Mushaf page coherent while iOS rotates
// the interface.
//
// WHY THIS IS NATIVE. On a rotation, UIKit animates the bounds of the window
// and of every view that the synchronous Fabric layout pass resizes, from the
// old size to the new size, over about 300 ms (the "morph"). The app cannot
// turn this animation off: `UIView.setAnimationsEnabled(false)` does not stop
// it, and when the app removes it, the first frame of the turn breaks. React
// Native sizes the page in JS from the window dimensions, and Skia draws it
// asynchronously, so the page content is at its final geometry while the
// frame around it morphs. The results are a cropped page, a page beside empty
// space, or two pages side by side. Only an animation in the same Core
// Animation timeline can keep the content in step with the morph.
//
// WHAT IT DOES. When the stage's bounds flip between portrait and landscape
// inside a UIKit animation, the stage:
//   1. Covers itself with a snapshot of the old frame (the last rendered
//      content), on a backdrop of the page edge colour.
//   2. When JS sends a mapping (the page text block in the old layout and in
//      the new layout), animates the snapshot from the old place to the new
//      place, and the live content from the old place to its own place. Both
//      animations copy the timing of the stage's own bounds animation, so
//      they stay in step with the UIKit morph on every frame.
//   3. Removes the cover two frames after JS reports that the new page has
//      painted. A turn to portrait removes it at once (the portrait page
//      shows the whole page). A turn to landscape removes it at the end of
//      the morph, because the landscape page shows only the top of the page.
// A timeout removes the cover if JS never reports.

struct RotationStageMapping: Record {
  @Field var token: Int = 0
  @Field var orientation: String = ""
  @Field var fromX: Double = 0
  @Field var fromY: Double = 0
  @Field var fromWidth: Double = 0
  @Field var toX: Double = 0
  @Field var toY: Double = 0
  @Field var toWidth: Double = 0
}

public class RotationStageModule: Module {
  public func definition() -> ModuleDefinition {
    Name("RotationStage")

    View(RotationStageView.self) {
      Prop("mapping") { (view: RotationStageView, mapping: RotationStageMapping?) in
        view.setMapping(mapping)
      }
      Prop("backdropColor") { (view: RotationStageView, color: UIColor?) in
        view.backdropColor = color
      }
      // A direct call, not a prop: a prop would wait for a React commit, and
      // during a turn the JS thread is busy mounting the neighbour pages.
      AsyncFunction("markPainted") { (view: RotationStageView, token: Int, orientation: String) in
        view.markPainted(token: token, orientation: orientation)
      }.runOnQueue(.main)
    }
  }
}

/// A uniform scale and a translation in stage coordinates: `p' = s * p + t`.
private struct Affine: Equatable {
  var s: CGFloat
  var tx: CGFloat
  var ty: CGFloat

  static let identity = Affine(s: 1, tx: 0, ty: 0)

  var inverse: Affine {
    Affine(s: 1 / s, tx: -tx / s, ty: -ty / s)
  }

  /// The layer transform that moves `layer` by this affine. A layer
  /// transform applies about the anchor point, so remove that offset.
  func transform(for layer: CALayer) -> CATransform3D {
    let anchor = layer.position
    let dx = tx - (1 - s) * anchor.x
    let dy = ty - (1 - s) * anchor.y
    return CATransform3DConcat(
      CATransform3DMakeScale(s, s, 1),
      CATransform3DMakeTranslation(dx, dy, 0)
    )
  }
}

private func orientation(of size: CGSize) -> String {
  size.width > size.height ? "landscape" : "portrait"
}

/// The keys of the frame animations that UIKit adds in a transition.
private let frameAnimationKeys = ["position", "bounds", "bounds.size", "bounds.origin"]
private let stageAnimationKey = "rotationStage"
/// The longest time that the cover stays when JS does not report a paint.
private let coverTimeout: TimeInterval = 1.5
/// Frames to wait after the paint report, so that the Skia draw that the
/// report follows is on screen.
private let framesAfterPaint = 2

private struct Turn {
  let from: CGSize
  let to: CGSize
  /// The JS token of this turn, known once a mapping for it arrives.
  var token: Int?
  var ready = false
  var morphDone = false
  var liveAffine: Affine?
}

final class RotationStageView: ExpoView {
  var backdropColor: UIColor?

  private var mapping: RotationStageMapping?
  private var turn: Turn?
  /// The highest JS token that a turn has used. A mapping or a paint report
  /// with this token or a lower one belongs to an earlier turn.
  private var usedToken = 0
  private var generation = 0
  private var cover: UIView?
  private var snapshot: UIView?
  private var frameWaiter: FrameWaiter?

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    clipsToBounds = true
  }

  // MARK: - Turn detection

  // Fabric sets `center` and `bounds`; UIKit can also set `frame`. The
  // observers compare with the last size seen, so one change starts one turn.
  private var lastSize: CGSize = .zero
  // Taken in `willSet`: `snapshotView` sizes itself to the current bounds, so
  // it must run while the bounds are still the old ones.
  private var pendingSnapshot: UIView?

  override var bounds: CGRect {
    willSet { sizeWillChange(to: newValue.size) }
    didSet { sizeDidChange() }
  }

  override var frame: CGRect {
    willSet { sizeWillChange(to: newValue.size) }
    didSet { sizeDidChange() }
  }

  private func isTurn(from old: CGSize, to new: CGSize) -> Bool {
    old != new
      && old.width > 0 && old.height > 0 && new.width > 0 && new.height > 0
      && orientation(of: old) != orientation(of: new)
      // Only a UIKit transition animates. A resize outside an animation
      // (split view, first layout) needs no cover.
      && UIView.inheritedAnimationDuration > 0
  }

  private func sizeWillChange(to new: CGSize) {
    guard pendingSnapshot == nil, isTurn(from: bounds.size, to: new) else { return }
    // The render server still holds the old frame: this captures it. During a
    // turn back, it captures the cover of the earlier turn as shown.
    pendingSnapshot = snapshotView(afterScreenUpdates: false)
  }

  private func sizeDidChange() {
    let new = bounds.size
    let old = lastSize
    lastSize = new
    let snap = pendingSnapshot
    pendingSnapshot = nil
    guard let snap, isTurn(from: old, to: new) else { return }
    beginTurn(from: old, to: new, snapshot: snap)
  }

  private func beginTurn(from old: CGSize, to new: CGSize, snapshot snap: UIView) {
    generation += 1
    let gen = generation

    // A turn back that starts before this one ended replaces it.
    endTurnState()

    // Set the new state before the cover enters the view tree, so that the
    // child hooks below know it is the cover. This runs inside the UIKit
    // transition animation: build the cover with animations off, or UIKit
    // fades its background in from clear and the live content shows through.
    let oldCover = cover
    let newCover = UIView()
    cover = newCover
    snapshot = snap
    turn = Turn(from: old, to: new)
    UIView.performWithoutAnimation {
      // The stage's model bounds are already the new size, but on screen they
      // morph from the old size. Cover the union of both, so no part of the
      // morphing stage shows the live content. The stage clips the rest.
      newCover.frame = CGRect(
        x: 0, y: 0,
        width: max(old.width, new.width),
        height: max(old.height, new.height)
      )
      newCover.backgroundColor = backdropColor ?? .clear
      newCover.isUserInteractionEnabled = false
      snap.frame = CGRect(origin: .zero, size: old)
      newCover.addSubview(snap)
      oldCover?.removeFromSuperview()
      addSubview(newCover)
    }

    // The transition commits at the end of this run loop turn. Read its
    // timing after that, to know when the morph ends.
    DispatchQueue.main.async { [weak self] in
      self?.scheduleMorphEnd(generation: gen)
    }
    // JS can render the new layout before UIKit resizes the stage.
    applyMapping()
    DispatchQueue.main.asyncAfter(deadline: .now() + coverTimeout) { [weak self] in
      guard let self, self.generation == gen, self.turn != nil else { return }
      self.finishTurn()
    }
  }

  private func scheduleMorphEnd(generation gen: Int) {
    guard generation == gen, turn != nil else { return }
    var remaining: CFTimeInterval = 0.35
    if let base = layer.animation(forKey: "bounds.size") {
      let now = layer.convertTime(CACurrentMediaTime(), from: nil)
      let speed = base.speed == 0 ? 1 : CFTimeInterval(base.speed)
      let begin = base.beginTime > 0 ? base.beginTime : now
      remaining = max(0, begin + base.duration / speed - now)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + remaining + 0.02) { [weak self] in
      guard let self, self.generation == gen, self.turn != nil else { return }
      self.turn?.morphDone = true
      self.updateCover()
    }
  }

  // MARK: - JS input

  func setMapping(_ newMapping: RotationStageMapping?) {
    mapping = newMapping
    applyMapping()
  }

  func markPainted(token: Int, orientation newOrientation: String) {
    guard let current = turn,
          isCurrent(token: token, orientation: newOrientation, turn: current)
    else { return }
    let gen = generation
    frameWaiter?.cancel()
    frameWaiter = FrameWaiter(frames: framesAfterPaint) { [weak self] in
      guard let self, self.generation == gen, self.turn != nil else { return }
      self.frameWaiter = nil
      self.turn?.ready = true
      self.updateCover()
    }
  }

  // MARK: - Animation

  private var liveViews: [UIView] {
    subviews.filter { $0 !== cover }
  }

  /// True when `token` and `orientation` belong to the turn in progress:
  /// the orientation it goes to, and a token that no earlier turn used. A
  /// newer token than the one the turn has is newer data for the same turn.
  private func isCurrent(token: Int, orientation target: String, turn current: Turn) -> Bool {
    guard target == orientation(of: current.to) else { return false }
    return token > usedToken && token >= (current.token ?? 0)
  }

  private func applyMapping() {
    guard let current = turn,
          let mapping,
          isCurrent(token: mapping.token, orientation: mapping.orientation, turn: current),
          mapping.fromWidth > 0, mapping.toWidth > 0
    else { return }
    turn?.token = mapping.token

    // Old layout -> new layout: the text block of the old page lands on the
    // text block of the new page.
    let s = CGFloat(mapping.toWidth / mapping.fromWidth)
    let forward = Affine(
      s: s,
      tx: CGFloat(mapping.toX) - s * CGFloat(mapping.fromX),
      ty: CGFloat(mapping.toY) - s * CGFloat(mapping.fromY)
    )
    turn?.liveAffine = forward.inverse

    if let snapshot {
      animate(snapshot.layer, from: .identity, to: forward)
    }
    for view in liveViews {
      stripFrameAnimations(view)
      animate(view.layer, from: forward.inverse, to: .identity)
    }
  }

  /// Sets the model transform to `to`, and animates from `from` with the
  /// timing of the stage's own bounds animation, so that both progress on
  /// the same curve as the UIKit morph.
  private func animate(_ target: CALayer, from: Affine, to: Affine) {
    let toTransform = to.transform(for: target)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    target.removeAnimation(forKey: stageAnimationKey)
    target.transform = toTransform
    CATransaction.commit()

    guard let base = layer.animation(forKey: "bounds.size"),
          let anim = base.copy() as? CABasicAnimation
    else { return }
    anim.keyPath = "transform"
    anim.fromValue = NSValue(caTransform3D: from.transform(for: target))
    anim.toValue = NSValue(caTransform3D: toTransform)
    anim.byValue = nil
    anim.isAdditive = false
    anim.delegate = nil
    anim.isRemovedOnCompletion = true
    target.add(anim, forKey: stageAnimationKey)
  }

  /// A view that Fabric re-used from the old layout can keep the frame
  /// animation of the old layout. The live content must sit at its final
  /// frame, and the stage animation moves it, so remove those animations.
  private func stripFrameAnimations(_ view: UIView) {
    for key in frameAnimationKeys {
      view.layer.removeAnimation(forKey: key)
    }
    for child in view.subviews {
      stripFrameAnimations(child)
    }
  }

  private func updateCover() {
    guard let current = turn, current.ready else { return }
    // A portrait page shows the whole page, so it can replace the cover at
    // once. A landscape page shows only its top, so wait for the morph end.
    let canUncover = current.morphDone || orientation(of: current.to) == "portrait"
    guard canUncover else { return }
    removeCover()
    if current.morphDone {
      finishTurn()
    }
  }

  private func removeCover() {
    guard let oldCover = cover else { return }
    for view in liveViews {
      stripFrameAnimations(view)
    }
    cover = nil
    snapshot = nil
    UIView.performWithoutAnimation {
      oldCover.removeFromSuperview()
    }
  }

  private func finishTurn() {
    removeCover()
    endTurnState()
  }

  /// Ends the turn in progress, if any, and puts the live content back at
  /// its own place. Leaves the cover to the caller.
  private func endTurnState() {
    frameWaiter?.cancel()
    frameWaiter = nil
    if let token = turn?.token {
      usedToken = max(usedToken, token)
    }
    turn = nil
    for view in liveViews {
      resetTransform(view)
    }
  }

  private func resetTransform(_ view: UIView) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    view.layer.removeAnimation(forKey: stageAnimationKey)
    view.layer.transform = CATransform3DIdentity
    CATransaction.commit()
  }

  // MARK: - Children

  override func didAddSubview(_ subview: UIView) {
    super.didAddSubview(subview)
    guard subview !== cover else { return }
    // Keep the cover on top of content that Fabric mounts during a turn, and
    // give that content the same animation as the rest of the live content.
    if let cover {
      bringSubviewToFront(cover)
    }
    if let affine = turn?.liveAffine {
      stripFrameAnimations(subview)
      animate(subview.layer, from: affine, to: .identity)
    }
  }

  override func willRemoveSubview(_ subview: UIView) {
    super.willRemoveSubview(subview)
    // Fabric can re-use this view elsewhere: give it back without a transform.
    if subview !== cover {
      resetTransform(subview)
    }
  }
}

/// Calls `action` after `frames` display frames, on the main thread.
private final class FrameWaiter: NSObject {
  private var link: CADisplayLink?
  private var remaining: Int
  private let action: () -> Void

  init(frames: Int, action: @escaping () -> Void) {
    remaining = frames
    self.action = action
    super.init()
    let link = CADisplayLink(target: self, selector: #selector(tick))
    link.add(to: .main, forMode: .common)
    self.link = link
  }

  @objc private func tick() {
    remaining -= 1
    guard remaining <= 0 else { return }
    cancel()
    action()
  }

  func cancel() {
    link?.invalidate()
    link = nil
  }
}
