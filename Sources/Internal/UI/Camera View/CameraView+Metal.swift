//
//  CameraView+Metal.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.


import SwiftUI
import MetalKit
import AVKit

@MainActor class CameraMetalView: MTKView {
    private(set) var parent: CameraManager!
    private(set) var ciContext: CIContext!
    private(set) var commandQueue: MTLCommandQueue!
    private(set) var currentFrame: CIImage?
    private(set) var focusIndicator: CameraFocusIndicatorView = .init()
    private(set) var isAnimating: Bool = false
    /// While false, incoming frames are tracked in `currentFrame` but not
    /// drawn, so the view keeps showing the last frame it presented.
    var isPresentingFrames: Bool = true
    /// Counts frames actually drawn, so callers can tell when a live frame
    /// has replaced the one the view was holding.
    private(set) var presentedFrameCount: Int = 0
    /// True while the pause cover is the opaque one (see `showPauseCover`).
    private(set) var pauseCoverConcealsLastFrame: Bool = false
    /// The focus square on screen, if any. Weak: it removes itself once faded.
    private(set) weak var focusIndicatorView: CameraFocusIndicatorContainer?
    /// True while the exposure sun is being dragged.
    private(set) var isAdjustingExposure: Bool = false
}

// MARK: Setup
extension CameraMetalView {
    func setup(parent: CameraManager) throws(MCameraError) {
        if SimulatorCamera.usesMock {
            // Simulator without a camera: no frames to show.
            print("📷 DEBUG MODE: Skipping Metal view setup (no camera frames)")
            self.parent = parent
            return
        }
        guard let metalDevice = MTLCreateSystemDefaultDevice() else { throw .cannotSetupMetalDevice }

        self.assignInitialValues(parent: parent, metalDevice: metalDevice)
        self.configureMetalView(metalDevice: metalDevice)
        self.addToParent(parent.cameraView)
    }
}
private extension CameraMetalView {
    func assignInitialValues(parent: CameraManager, metalDevice: MTLDevice) {
        self.parent = parent
        self.ciContext = CIContext(mtlDevice: metalDevice)
        self.commandQueue = metalDevice.makeCommandQueue()
    }
    func configureMetalView(metalDevice: MTLDevice) {
        guard let cameraView = self.parent.cameraView else { return }
        cameraView.alpha = 0

        self.delegate = self
        self.device = metalDevice
        self.isPaused = true
        self.enableSetNeedsDisplay = false
        self.framebufferOnly = false
        self.autoResizeDrawable = false
        self.contentMode = .scaleAspectFill
        self.clipsToBounds = true
    }
}


// MARK: - ANIMATIONS



// MARK: Camera Entrance
extension CameraMetalView {
    func performCameraEntranceAnimation() {
        // Not set when the camera failed to set up.
        guard let parent = parent else { return }
        
        UIView.animate(withDuration: 0.33) { [self] in
            parent.cameraView.alpha = 1
        }
    }
}

// MARK: Image Capture
extension CameraMetalView {
    func performImageCaptureAnimation() {
        guard let cameraView = parent.cameraView else { return }
        let blackMatte = createBlackMatte()

        cameraView.addSubview(blackMatte)
        animateBlackMatte(blackMatte)
    }
}
private extension CameraMetalView {
    func createBlackMatte() -> UIView {
        guard let cameraView = parent.cameraView else { return UIView() }
        let view = UIView()
        view.frame = cameraView.frame
        view.backgroundColor = .init(resource: .mijickBackgroundPrimary)
        view.alpha = 0
        return view
    }
    func animateBlackMatte(_ view: UIView) {
        UIView.animate(withDuration: 0.16, animations: { view.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.16, animations: { view.alpha = 0 }) { _ in
                view.removeFromSuperview()
            }
        }
    }
}

// MARK: Camera Flip
extension CameraMetalView {
    func beginCameraFlipAnimation() async {
        let snapshot = createSnapshot()
        isAnimating = true
        insertBlurView(snapshot)
        animateBlurFlip()

        await Task.sleep(seconds: 0.01)
    }
    func finishCameraFlipAnimation() async {
        guard let blurView = parent.cameraView.viewWithTag(.blurViewTag) else { return }

        await Task.sleep(seconds: 0.44)
        UIView.animate(withDuration: 0.3, animations: { blurView.alpha = 0 }) { [self] _ in
            blurView.removeFromSuperview()
            isAnimating = false
        }
    }
}
private extension CameraMetalView {
    func createSnapshot() -> UIImage? {
        guard let currentFrame else { return nil }

        let image = UIImage(ciImage: currentFrame)
        return image
    }
    func insertBlurView(_ snapshot: UIImage?) {
        guard let cameraView = parent.cameraView else { return }
        let blurView = UIImageView(frame: cameraView.frame)
        blurView.image = snapshot
        blurView.contentMode = .scaleAspectFill
        blurView.clipsToBounds = true
        blurView.tag = .blurViewTag
        blurView.applyBlurEffect(style: .regular)

        cameraView.addSubview(blurView)
    }
    func animateBlurFlip() {
        guard let cameraView = parent.cameraView else { return }
        UIView.transition(with: cameraView, duration: 0.44, options: cameraFlipAnimationTransition) {}
    }
}
private extension CameraMetalView {
    var cameraFlipAnimationTransition: UIView.AnimationOptions { parent.attributes.cameraPosition == .back ? .transitionFlipFromLeft : .transitionFlipFromRight }
}

// MARK: Session Pause
extension CameraMetalView {
    /// Covers the preview with a blurred copy of its last frame while the
    /// session is stopped. On restart the preview holds that frame until the
    /// device has settled (see `isPresentingFrames`), and the scene may be a
    /// different one by then, so the cover dissolves into the live feed
    /// instead of the frame underneath it being swapped in one step.
    ///
    /// - Parameter concealingLastFrame: Uses an opaque black cover instead.
    ///   For pauses where the last frame must not be shown again in any form,
    ///   such as the app leaving the foreground while pointed at something
    ///   private. It replaces a blurred cover that is already up.
    func showPauseCover(concealingLastFrame: Bool) {
        guard let cameraView = parent?.cameraView else { return }

        if let existingCover = cameraView.viewWithTag(.pauseCoverTag) {
            guard concealingLastFrame, !pauseCoverConcealsLastFrame else { return }
            existingCover.removeFromSuperview()
        }

        let cover = concealingLastFrame ? makeOpaqueCover() : makePauseCover(width: cameraView.bounds.width)
        pauseCoverConcealsLastFrame = concealingLastFrame
        cover.tag = .pauseCoverTag
        cover.frame = cameraView.bounds
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cameraView.addSubview(cover)
    }
    func hidePauseCover() {
        guard let cover = parent?.cameraView?.viewWithTag(.pauseCoverTag) else { return }

        // Untagged first, so a pause during the fade gets a fresh cover.
        cover.tag = 0
        UIView.animate(withDuration: 0.3, animations: { cover.alpha = 0 }) { _ in
            cover.removeFromSuperview()
        }
    }
}
private extension CameraMetalView {
    func makeOpaqueCover() -> UIView {
        let cover = UIView()
        cover.backgroundColor = .black
        return cover
    }
    func makePauseCover(width: CGFloat) -> UIView {
        // A rendered blur rather than a UIVisualEffectView: it adds no tint to
        // the frame, and its opacity can be animated, which an effect view's cannot.
        guard let snapshot = makeBlurredSnapshot(width: width) else {
            return UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        }

        let imageView = UIImageView(image: snapshot)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        return imageView
    }
    /// Rendered at point size, not sensor size: the result is blurred anyway
    /// and this runs on the main thread.
    func makeBlurredSnapshot(width: CGFloat) -> UIImage? {
        guard let frame = currentFrame, let ciContext, frame.extent.width > 0, width > 0 else { return nil }

        let scale = width / frame.extent.width
        let scaledFrame = frame.transformed(by: .init(scaleX: scale, y: scale))
        let blurredFrame = scaledFrame
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 30)
            .cropped(to: scaledFrame.extent)

        // Same color space the preview is drawn in, so the cover matches it.
        guard let cgImage = ciContext.createCGImage(blurredFrame, from: scaledFrame.extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB()) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

// MARK: Camera Focus
extension CameraMetalView {
    var isFocusIndicatorVisible: Bool { focusIndicatorView?.superview != nil }

    func showFocusIndicator(at touchPoint: CGPoint, state: CameraFocusIndicatorContainer.State, showsExposureControl: Bool) {
        guard let cameraView = parent?.cameraView else { return }
        hideFocusIndicator()

        let indicator = focusIndicator.create(at: touchPoint, in: cameraView.bounds, state: state, showsExposureControl: showsExposureControl)
        cameraView.addSubview(indicator)
        focusIndicatorView = indicator
        animateFocusIndicatorEntrance(indicator)
    }
    func hideFocusIndicator() {
        focusIndicatorView?.removeFromSuperview()
        focusIndicatorView = nil
        isAdjustingExposure = false
    }
    /// The held lock takes: the throb stops and the square pulses.
    func commitFocusLock() {
        guard let indicator = focusIndicatorView else { return }

        indicator.stopThrob()
        indicator.state = .locked
        indicator.layer.removeAllAnimations()
        indicator.alpha = 1
        animateFocusLockEntrance(indicator)
    }
    /// Let go before the lock took: the square fades as after a tap.
    func cancelPendingFocusLock() {
        guard let indicator = focusIndicatorView, indicator.state == .pendingLock else { return }

        indicator.stopThrob()
        indicator.state = .focused
        scheduleFocusIndicatorFade(indicator)
    }
}

// MARK: Exposure Sun
extension CameraMetalView {
    /// Holds the square fully visible, with the sun's line showing, until the drag ends.
    func beginExposureAdjustment() {
        guard let indicator = focusIndicatorView else { return }

        isAdjustingExposure = true
        indicator.layer.removeAllAnimations()
        indicator.transform = .identity
        indicator.alpha = 1
        indicator.setExposureLineVisible(true)
    }
    func setExposureIndicatorFraction(_ fraction: CGFloat) {
        focusIndicatorView?.exposureFraction = fraction
    }
    func endExposureAdjustment() {
        isAdjustingExposure = false
        guard let indicator = focusIndicatorView else { return }

        indicator.setExposureLineVisible(false)
        scheduleFocusIndicatorFade(indicator)
    }
}
private extension CameraMetalView {
    func animateFocusIndicatorEntrance(_ indicator: CameraFocusIndicatorContainer) {
        if indicator.state == .pendingLock { indicator.startThrob() }

        UIView.animate(withDuration: 0.44, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0, animations: { indicator.transform = .identity }) { [weak self, weak indicator] finished in
            // A pending lock holds the square until it is committed or let go.
            guard finished, let self, let indicator, indicator.state == .focused else { return }
            self.scheduleFocusIndicatorFade(indicator)
        }
    }
    /// The lock taking hold, as in the Camera app: the square, already at its
    /// size, pulses up once and settles over 0.18 s. The moves are evenly
    /// timed and linear, so it reads as precise rather than springy. A light
    /// tap marks the moment the lock takes.
    func animateFocusLockEntrance(_ indicator: CameraFocusIndicatorContainer) {
        let pulse = CGAffineTransform(scaleX: 1.12, y: 1.12)
        let steps: [CGAffineTransform] = [pulse, .identity]
        let stepDuration = 0.09
        indicator.transform = .identity
        UIImpactFeedbackGenerator(style: .light, view: indicator).impactOccurred()

        UIView.animateKeyframes(withDuration: stepDuration * Double(steps.count), delay: 0, options: [.calculationModeLinear], animations: {
            for (index, transform) in steps.enumerated() {
                UIView.addKeyframe(withRelativeStartTime: Double(index) / Double(steps.count), relativeDuration: 1 / Double(steps.count)) {
                    indicator.transform = transform
                }
            }
        }) { [weak self, weak indicator] finished in
            // UIKit runs animation completions on the main thread.
            MainActor.assumeIsolated {
                guard finished, let self, let indicator else { return }
                self.scheduleFocusIndicatorFade(indicator)
            }
        }
    }
    /// Dims the square, then removes it. A locked square dims less and stays,
    /// so the lock stays visible until it ends.
    func scheduleFocusIndicatorFade(_ indicator: CameraFocusIndicatorContainer) {
        UIView.animate(withDuration: 0.44, delay: 1.44, options: [], animations: { indicator.alpha = indicator.isLocked ? 0.5 : 0.2 }) { [weak indicator] finished in
            guard finished, let indicator, !indicator.isLocked else { return }

            UIView.animate(withDuration: 0.44, delay: 1.44, options: [], animations: { indicator.alpha = 0 }) { [weak indicator] finished in
                guard finished else { return }
                indicator?.removeFromSuperview()
            }
        }
    }
}

// MARK: Camera Orientation
extension CameraMetalView {
    func beginCameraOrientationAnimation(if shouldAnimate: Bool) async { if shouldAnimate {
        // Removed alpha manipulation - no black flash during orientation changes
        await Task.sleep(seconds: 0.1)
    }}
    func finishCameraOrientationAnimation(if shouldAnimate: Bool) { if shouldAnimate {
        // Removed alpha manipulation - smooth orientation transition
    }}
}


// MARK: - CAPTURING FRAMES



// MARK: Capture
extension CameraMetalView: @preconcurrency AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let cvImageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let currentFrame = captureCurrentFrame(cvImageBuffer)
        let currentFrameWithFiltersApplied = applyingFiltersToCurrentFrame(currentFrame)
        redrawCameraView(currentFrameWithFiltersApplied)
        if isPresentingFrames { parent.qrCodeOutput.previewDidDrawFrame(cvImageBuffer) }
    }
}
private extension CameraMetalView {
    func captureCurrentFrame(_ cvImageBuffer: CVImageBuffer) -> CIImage {
        let currentFrame = CIImage(cvImageBuffer: cvImageBuffer)
        return currentFrame.oriented(parent.attributes.frameOrientation)
    }
    func applyingFiltersToCurrentFrame(_ currentFrame: CIImage) -> CIImage {
        currentFrame.applyingFilters(parent.attributes.cameraFilters)
    }
    func redrawCameraView(_ frame: CIImage) {
        currentFrame = frame
        guard isPresentingFrames else { return }
        draw()
        presentedFrameCount &+= 1
    }
}

// MARK: Draw
extension CameraMetalView: MTKViewDelegate {
    func draw(in view: MTKView) {
        // With marks on a QR code, the frame and the marks have to reach the
        // screen together, or the marks are a refresh behind now and then.
        let isMarkingCode = parent.qrCodeOutput.isMarking
        if view.presentsWithTransaction != isMarkingCode { view.presentsWithTransaction = isMarkingCode }

        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let ciImage = currentFrame,
              let currentDrawable = view.currentDrawable
        else { return }

        changeDrawableSize(view, ciImage)
        renderView(view, currentDrawable, commandBuffer, ciImage)
        commitBuffer(currentDrawable, commandBuffer)
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}
private extension CameraMetalView {
    func changeDrawableSize(_ view: MTKView, _ ciImage: CIImage) {
        view.drawableSize = ciImage.extent.size
    }
    func renderView(_ view: MTKView, _ currentDrawable: any CAMetalDrawable, _ commandBuffer: any MTLCommandBuffer, _ ciImage: CIImage) { ciContext.render(
        ciImage,
        to: currentDrawable.texture,
        commandBuffer: commandBuffer,
        bounds: .init(origin: .zero, size: view.drawableSize),
        colorSpace: CGColorSpaceCreateDeviceRGB()
    )}
    func commitBuffer(_ currentDrawable: any CAMetalDrawable, _ commandBuffer: any MTLCommandBuffer) {
        guard presentsWithTransaction else {
            commandBuffer.present(currentDrawable)
            return commandBuffer.commit()
        }
        // The order Apple asks for when a drawable is presented with Core Animation's own changes.
        commandBuffer.commit()
        commandBuffer.waitUntilScheduled()
        currentDrawable.present()
    }
}
