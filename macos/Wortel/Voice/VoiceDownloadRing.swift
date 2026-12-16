import AppKit

/// The titlebar phone's ring while the voice downloads, and its "!" when
/// the download stopped (`VoiceCallBackLook.Download`, `VoiceCallButton`).
///
/// **The ring.** A circle around the glyph, 25pt across in the 28pt button
/// (1.5pt clear of the button's edge, about as far as the handset is clear
/// of it), drawn at the glyph's own stroke weight (1.25pt, as a 14pt
/// regular symbol's lines are), so it reads as part of the icon and not
/// as a control of its own. No colour: the track is the disabled glyph's
/// strength (`Chrome.disabledOnGlass`, `sidebar-ring`), the arc the
/// glyph's (`Chrome.glyphOnGlass`), from 12 o'clock clockwise with round
/// ends, and while the download waits for the network the arc steps back
/// to the faint strength (`Chrome.faintOnGlass`), where it stopped. Blue
/// would be the accent and the call-back dot both. With no count yet (the
/// free space being read) a quarter of it turns once a second; with Reduce
/// Motion only the track shows. A call-back's blue dot sits on the ring's
/// edge with a gap cut around it, as a titlebar dot has one cut in its
/// glyph (`GlyphBadge`).
///
/// **How it comes and goes.** It fades in over the opening time
/// (`Motion.opening`). A new count moves the arc in 0.4 s on the app's
/// curve: the count comes about once a second, so the arc moves on rather
/// than steps. Done, the arc closes the circle, holds a moment and the
/// ring fades (0.3 s): the one moment worth watching. Stopped or
/// cancelled, it goes in the closing time (`Motion.closing`). Reduce
/// Motion keeps the fades.
///
/// **The "!".** The phone with a filled badge on its free lower-left
/// corner and an exclamation mark cut out of it, built on Apple's own
/// `phone.badge.checkmark` (the badge where Apple puts the phone's
/// badges, the handset moved for it), drawn as a template so it takes the
/// glyph's colour. A shape, never another dot: red is a missed call, blue
/// a call-back waiting, green and orange a call on.
@MainActor
final class VoiceDownloadRing {
    /// Across, edge to edge, and the line's width.
    static let diameter: CGFloat = 25
    static let lineWidth: CGFloat = 1.25
    /// The gap kept around a dot on the ring: a dot's own (`GlyphBadge.gap`).
    static let dotGap: CGFloat = GlyphBadge.gap

    private let container = CALayer()
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let cut = CAShapeLayer()
    /// What is drawn: the ring's look, or `.none` once it has gone.
    private var shown = VoiceCallBackLook.Download.none
    /// Bumped by each change, so a finish's delayed fade that finds a newer
    /// look since does nothing.
    private var generation = 0
    private var flipped = false

    init(in host: CALayer) {
        container.opacity = 0
        container.isHidden = true
        for shape in [track, arc] {
            shape.fillColor = nil
            shape.lineWidth = Self.lineWidth
            shape.lineCap = .round
            container.addSublayer(shape)
        }
        arc.strokeEnd = 0
        cut.fillRule = .evenOdd
        cut.fillColor = NSColor.black.cgColor
        container.mask = cut
        host.addSublayer(container)
    }

    // MARK: Showing it

    /// Shows the download's look: the ring for `.ring` and `.paused`, gone
    /// for anything else; `finished`, gone because the voice is ready, so
    /// it closes the circle first.
    func show(_ download: VoiceCallBackLook.Download, finished: Bool, appearance: NSAppearance) {
        let next: VoiceCallBackLook.Download = switch download {
        case .ring, .paused: download
        case .none, .failed: .none
        }
        guard next != shown else { return }
        let was = shown
        shown = next
        generation += 1
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        switch next {
        case .ring(let fraction):
            spin(fraction == nil && !still)
            arc.isHidden = fraction == nil && still
            move(to: fraction ?? 0.25, animated: was != .none && fraction != nil)
            colour(appearance)
            appear()
        case .paused(let fraction):
            spin(false)
            arc.isHidden = false
            move(to: fraction, animated: was != .none)
            colour(appearance)
            appear()
        case .none, .failed:
            go(closing: finished && was != .none)
        }
    }

    private func appear() {
        guard container.isHidden || container.opacity < 1 else { return }
        container.removeAnimation(forKey: "fade")
        let from = container.isHidden ? 0 : container.presentation()?.opacity ?? container.opacity
        container.isHidden = false
        fade(from: from, to: 1, duration: Motion.opening, delay: 0)
    }

    /// Away: at once in the closing time, or, done, the circle closed first.
    private func go(closing: Bool) {
        guard !container.isHidden else { return }
        let token = generation
        let from = container.presentation()?.opacity ?? container.opacity
        if closing {
            spin(false)
            arc.isHidden = false
            move(to: 1, animated: true)
            fade(from: from, to: 0, duration: 0.3, delay: 0.55)
        } else {
            fade(from: from, to: 0, duration: Motion.closing, delay: 0)
        }
        let after = closing ? 0.9 : Motion.closing
        DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
            guard let self, self.generation == token else { return }
            self.container.isHidden = true
            self.spin(false)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.arc.strokeEnd = 0
            CATransaction.commit()
        }
    }

    private func fade(from: Float, to: Float, duration: TimeInterval, delay: TimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.opacity = to
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = duration
        fade.beginTime = delay > 0 ? CACurrentMediaTime() + delay : 0
        fade.fillMode = .backwards
        fade.timingFunction = Motion.curve
        container.add(fade, forKey: "fade")
    }

    /// The arc to `fraction` of the circle, moving on from where it is.
    private func move(to fraction: Double, animated: Bool) {
        let to = CGFloat(min(max(fraction, 0), 1))
        let from = arc.presentation()?.strokeEnd ?? arc.strokeEnd
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.strokeEnd = to
        CATransaction.commit()
        arc.removeAnimation(forKey: "end")
        guard animated, abs(from - to) > 0.0005 else { return }
        let move = CABasicAnimation(keyPath: "strokeEnd")
        move.fromValue = from
        move.toValue = to
        move.duration = 0.4
        move.timingFunction = Motion.curve
        arc.add(move, forKey: "end")
    }

    /// A quarter of the ring going round, once a second, while there is no
    /// count; still otherwise.
    private func spin(_ on: Bool) {
        guard on else { return arc.removeAnimation(forKey: "spin") }
        guard arc.animation(forKey: "spin") == nil else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        // Clockwise on screen: y runs down in a flipped view.
        turn.toValue = (flipped ? 1 : -1) * 2 * Double.pi
        turn.duration = 1
        turn.repeatCount = .infinity
        arc.add(turn, forKey: "spin")
    }

    // MARK: Drawing it

    /// Where it sits: centred in `bounds`, in the view's own coordinates
    /// (`flipped` as the view is), with a gap cut around `dot` if a dot
    /// shows.
    func layout(bounds: CGRect, flipped: Bool, dot: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.flipped = flipped
        container.frame = bounds
        let radius = (Self.diameter - Self.lineWidth) / 2
        // From 12 o'clock, clockwise on screen, whichever way y runs.
        let path = CGMutablePath()
        if flipped {
            path.addArc(center: CGPoint(x: bounds.width / 2, y: bounds.height / 2), radius: radius,
                        startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        } else {
            path.addArc(center: CGPoint(x: bounds.width / 2, y: bounds.height / 2), radius: radius,
                        startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
        }
        for shape in [track, arc] {
            shape.frame = CGRect(origin: .zero, size: bounds.size)
            shape.path = path
        }
        let mask = CGMutablePath()
        mask.addRect(CGRect(origin: .zero, size: bounds.size).insetBy(dx: -2, dy: -2))
        if let dot {
            let around = dot.insetBy(dx: -Self.dotGap, dy: -Self.dotGap)
            mask.addEllipse(in: around.offsetBy(dx: -bounds.minX, dy: -bounds.minY))
        }
        cut.frame = CGRect(origin: .zero, size: bounds.size)
        cut.path = mask
        CATransaction.commit()
    }

    /// A layer holds a fixed CGColor: resolved for the button's
    /// appearance, and again when it changes.
    func colour(_ appearance: NSAppearance) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        appearance.performAsCurrentDrawingAppearance {
            track.strokeColor = Chrome.disabledOnGlass.cgColor
            if case .paused = shown {
                arc.strokeColor = Chrome.faintOnGlass.cgColor
            } else {
                arc.strokeColor = Chrome.glyphOnGlass.cgColor
            }
        }
        CATransaction.commit()
    }

    // MARK: The "!"

    /// The phone with the "!" badge, at the titlebar's glyph size: a
    /// template, made once.
    static let failedGlyph: NSImage? = {
        guard let base = NSImage(systemSymbolName: "phone.badge.checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)),
              let mark = NSImage(systemSymbolName: "exclamationmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 5.5, weight: .bold)) else { return nil }
        let size = base.size
        let image = NSImage(size: size, flipped: false) { rect in
            base.draw(in: rect)
            // The badge's disc, filled over its checkmark: measured on the
            // symbol at 14pt (18 by 18 points), centred 4.4 from its left
            // and 5.3 from its foot, 6.9 across.
            let spot = VoiceDownloadRing.badgeCentre
            let radius = VoiceDownloadRing.badgeRadius
            let centre = CGPoint(x: spot.x * size.width, y: spot.y * size.height)
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius,
                                        width: radius * 2, height: radius * 2)).fill()
            // The mark's ink centred on it, cut out.
            let ink = mark.alignmentRect
            mark.draw(in: NSRect(origin: NSPoint(x: centre.x - ink.midX, y: centre.y - ink.midY), size: mark.size),
                      from: .zero, operation: .destinationOut, fraction: 1)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Voice download stopped"
        return image
    }()

    /// Where `phone.badge.checkmark` draws its badge, as fractions of the
    /// symbol's size from its lower left, and the badge's radius, a hair
    /// over its own so no ring of the checkmark's edge shows.
    private static let badgeCentre = CGPoint(x: 4.39 / 18, y: 5.34 / 18)
    private static let badgeRadius: CGFloat = 3.5
}
