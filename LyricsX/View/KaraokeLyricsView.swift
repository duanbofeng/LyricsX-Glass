//
//  KaraokeLyricsView.swift
//  LyricsX - https://github.com/ddddxxx/LyricsX
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import Cocoa
import SnapKit

class KaraokeLyricsView: NSView {
    
    private let backgroundView: NSView
    private var glassView: NSView?
    private let stackView: NSStackView
    
    @objc dynamic var isVertical = false {
        didSet {
            stackView.orientation = isVertical ? .horizontal : .vertical
            (isVertical ? displayLine2 : displayLine1).map { stackView.insertArrangedSubview($0, at: 0) }
            updateFontSize()
        }
    }
    
    @objc dynamic var drawFurigana = false
    
    @objc dynamic var font = NSFont.labelFont(ofSize: 24) { didSet { updateFontSize() } }
    @objc dynamic var textColor = #colorLiteral(red: 1, green: 1, blue: 1, alpha: 1)
    @objc dynamic var shadowColor = #colorLiteral(red: 0, green: 1, blue: 0.8333333333, alpha: 1)
    @objc dynamic var progressColor = #colorLiteral(red: 0, green: 1, blue: 0.8333333333, alpha: 1)
    @objc dynamic var backgroundColor = #colorLiteral(red: 0, green: 0, blue: 0, alpha: 0.6018835616) {
        didSet {
            backgroundView.layer?.backgroundColor = glassView == nil ? backgroundColor.cgColor : NSColor.clear.cgColor
        }
    }
    
    @objc dynamic var shouldHideWithMouse = true {
        didSet {
            updateTrackingAreas()
        }
    }
    
    var displayLine1: KaraokeLabel?
    var displayLine2: KaraokeLabel?
    
    override init(frame frameRect: NSRect) {
        stackView = NSStackView(frame: frameRect)
        stackView.orientation = .vertical
        stackView.autoresizingMask = [.width, .height]
        backgroundView = NSView()
        backgroundView.wantsLayer = true
        super.init(frame: frameRect)
        wantsLayer = true
        addSubview(backgroundView)
        backgroundView.snp.makeConstraints { $0.edges.equalToSuperview() }
        backgroundView.addSubview(stackView)
        backgroundView.layer?.cornerRadius = 12
    }
    
    required init?(coder decoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func setGlassEnabled(_ enabled: Bool) {
        glassView?.removeFromSuperview()
        glassView = nil
        if enabled {
            let surface = makeGlassSurface()
            backgroundView.addSubview(surface, positioned: .below, relativeTo: stackView)
            surface.snp.makeConstraints { $0.edges.equalToSuperview() }
            glassView = surface
        }
        backgroundView.layer?.backgroundColor = enabled ? NSColor.clear.cgColor : backgroundColor.cgColor
        stackView.wantsLayer = true
        stackView.layer?.shadowColor = NSColor.black.cgColor
        stackView.layer?.shadowOffset = CGSize(width: 0, height: -1)
        stackView.layer?.shadowRadius = 2
        stackView.layer?.shadowOpacity = enabled ? 0.8 : 0
        updateFontSize()
    }

    private func makeGlassSurface() -> NSView {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.style = .clear
            glass.tintColor = nil
            return glass
        }
        #endif
        return SculptedGlassView(frame: .zero)
    }

    private func updateFontSize() {
        var insetX = font.pointSize
        var insetY = insetX / 3
        if isVertical {
            (insetX, insetY) = (insetY, insetX)
        }
        stackView.snp.remakeConstraints {
            $0.edges.equalToSuperview().inset(NSEdgeInsets(top: insetY, left: insetX, bottom: insetY, right: insetX))
        }
        stackView.spacing = font.pointSize / 3
        backgroundView.layer?.cornerRadius = font.pointSize / 2
        let radius = font.pointSize * 0.9
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            glass.cornerRadius = radius
            return
        }
        #endif
        (glassView as? SculptedGlassView)?.radius = radius
    }
    
    private func lyricsLabel(_ content: String) -> KaraokeLabel {
        if let view = stackView.subviews.lazy.compactMap({ $0 as? KaraokeLabel }).first(where: { !stackView.arrangedSubviews.contains($0) }) {
            view.alphaValue = 0
            view.stringValue = content
            view.removeProgressAnimation()
            view.removeFromSuperview()
            return view
        }
        return KaraokeLabel(labelWithString: content).then {
            $0.bind(\.font, to: self, withKeyPath: \.font)
            $0.bind(\.textColor, to: self, withKeyPath: \.textColor)
            $0.bind(\.progressColor, to: self, withKeyPath: \.progressColor)
            $0.bind(\._shadowColor, to: self, withKeyPath: \.shadowColor)
            $0.bind(\.isVertical, to: self, withKeyPath: \.isVertical)
            $0.bind(\.drawFurigana, to: self, withKeyPath: \.drawFurigana)
            $0.alphaValue = 0
        }
    }
    
    func displayLrc(_ firstLine: String, secondLine: String = "") {
        if !firstLine.isEmpty && firstLine != displayLine1?.stringValue {
            (glassView as? SculptedGlassView)?.reflectLineChange()
        }
        var toBeHide = stackView.arrangedSubviews.compactMap { $0 as? KaraokeLabel }
        var toBeShow: [NSTextField] = []
        var shouldHideAll = false
        
        let index = isVertical ? 0 : 1
        if firstLine.trimmingCharacters(in: .whitespaces).isEmpty {
            displayLine1 = nil
            shouldHideAll = true
        } else if toBeHide.count == 2, toBeHide[index].stringValue == firstLine {
            displayLine1 = toBeHide[index]
            toBeHide.remove(at: index)
        } else {
            let label = lyricsLabel(firstLine)
            displayLine1 = label
            toBeShow.append(label)
        }
        
        if !secondLine.trimmingCharacters(in: .whitespaces).isEmpty {
            let label = lyricsLabel(secondLine)
            displayLine2 = label
            toBeShow.append(label)
        } else {
            displayLine2 = nil
        }
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            context.allowsImplicitAnimation = true
            context.timingFunction = .swiftOut
            toBeHide.forEach {
                stackView.removeArrangedSubview($0)
                $0.isHidden = true
                $0.alphaValue = 0
                $0.removeProgressAnimation()
            }
            toBeShow.forEach {
                if isVertical {
                    stackView.insertArrangedSubview($0, at: 0)
                } else {
                    stackView.addArrangedSubview($0)
                }
                $0.isHidden = false
                $0.alphaValue = 1
            }
            displayLine1?.alphaValue = 1
            displayLine2?.alphaValue = glassView == nil ? 1 : 0.55
            isHidden = shouldHideAll
            layoutSubtreeIfNeeded()
        }, completionHandler: {
            self.mouseTest()
        })
    }
    
    // MARK: - Event
    
    private var trackingArea: NSTrackingArea?
    
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingArea.map(removeTrackingArea)
        if shouldHideWithMouse {
            let trackingOptions: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .assumeInside, .enabledDuringMouseDrag]
            trackingArea = NSTrackingArea(rect: bounds, options: trackingOptions, owner: self)
            trackingArea.map(addTrackingArea)
        }
        mouseTest()
    }
    
    private func mouseTest() {
        if shouldHideWithMouse,
            let point = NSEvent.mouseLocation(in: self),
            bounds.contains(point) {
            animator().alphaValue = 0
        } else {
            animator().alphaValue = 1
        }
    }
    
    override func mouseEntered(with event: NSEvent) {
        animator().alphaValue = 0
    }
    
    override func mouseExited(with event: NSEvent) {
        animator().alphaValue = 1
    }
    
}

extension NSEvent {
    
    class func mouseLocation(in view: NSView) -> NSPoint? {
        guard let window = view.window else { return nil }
        let windowLocation = window.convertFromScreen(NSRect(origin: NSEvent.mouseLocation, size: .zero)).origin
        return view.convert(windowLocation, from: nil)
    }
}

extension NSTextField {
    
    // swiftlint:disable:next identifier_name
    @objc dynamic var _shadowColor: NSColor? {
        get {
            return shadow?.shadowColor
        }
        set {
            shadow = newValue.map { color in
                NSShadow().then {
                    $0.shadowBlurRadius = 3
                    $0.shadowColor = color
                    $0.shadowOffset = .zero
                }
            }
        }
    }
}

// The backdrop samples the real window behind the lyrics. Separate masked layers
// shape the rim without filtering the type or requesting screen capture access.
private final class SculptedGlassView: NSView {
    private let backdrop = NSVisualEffectView()
    private let bodyTint = CAGradientLayer()
    private let bevel = CAGradientLayer()
    private let lip = CAGradientLayer()
    private let reflection = CAGradientLayer()
    private let bevelMask = CAShapeLayer()
    private let lipMask = CAShapeLayer()
    var radius: CGFloat = 22 { didSet { needsLayout = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        backdrop.material = .underWindowBackground
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        addSubview(backdrop)
        let optics = NSView(frame: bounds)
        optics.wantsLayer = true
        optics.autoresizingMask = [.width, .height]
        addSubview(optics, positioned: .above, relativeTo: backdrop)
        for gradient in [bodyTint, bevel, lip, reflection] {
            optics.layer?.addSublayer(gradient)
        }
        func tint(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor {
            return NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor
        }
        let pearl = tint(0.9, 1, 1, 0.92)
        let lilac = tint(0.74, 0.72, 1, 0.20)
        let azure = tint(0.5, 0.94, 1, 0.35)
        let shade = tint(0.08, 0.14, 0.22, 0.46)
        bodyTint.colors = [tint(1, 1, 1, 0.20), tint(1, 1, 1, 0.015),
                           tint(0, 0, 0, 0.025), tint(1, 1, 1, 0.15)]
        bodyTint.locations = [0, 0.09, 0.9, 1]
        bevel.colors = [pearl, lilac, shade, azure, shade, pearl]
        lip.colors = [pearl, shade, pearl, lilac, azure]
        for gradient in [bevel, lip] {
            gradient.startPoint = CGPoint(x: 0.02, y: 1)
            gradient.endPoint = CGPoint(x: 0.98, y: 0)
        }
        bevel.mask = bevelMask
        lip.mask = lipMask
        for mask in [bevelMask, lipMask] {
            mask.fillColor = nil
            mask.strokeColor = NSColor.white.cgColor
        }
        reflection.colors = [NSColor.clear.cgColor, pearl, NSColor.clear.cgColor]
        reflection.locations = [0.27, 0.50, 0.73]
        reflection.startPoint = CGPoint(x: 0, y: 0.52)
        reflection.endPoint = CGPoint(x: 1, y: 0.48)
        reflection.opacity = 0
        let reflectionMask = CAShapeLayer()
        reflectionMask.fillColor = nil
        reflectionMask.strokeColor = NSColor.white.cgColor
        reflection.mask = reflectionMask
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshContrast),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        refreshContrast()
    }

    deinit { NSWorkspace.shared.notificationCenter.removeObserver(self) }

    @objc private func refreshContrast() {
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        backdrop.isHidden = solid
        layer?.backgroundColor = solid ? NSColor(white: 0.12, alpha: 1).cgColor : NSColor.clear.cgColor
        needsLayout = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let r = min(radius + 5, min(bounds.width, bounds.height) / 2)
        layer?.cornerRadius = r
        backdrop.frame = bounds
        // A shaped mask also clips the window-server material at the corners.
        let maskImage = NSImage(size: bounds.size, flipped: false) { rect in
            // Let the desktop show through the center; blur mostly at the perimeter.
            let outline = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
            NSColor.black.withAlphaComponent(0.12).setFill()
            outline.fill()
            outline.addClip()
            outline.lineWidth = 7
            NSColor.black.withAlphaComponent(0.60).setStroke()
            outline.stroke()
            return true
        }
        backdrop.maskImage = maskImage
        for gradient in [bodyTint, bevel, lip, reflection] { gradient.frame = bounds }
        func rim(_ mask: CAShapeLayer, width: CGFloat) {
            mask.frame = bounds
            mask.lineWidth = width
            let inset = width / 2
            mask.path = CGPath(roundedRect: bounds.insetBy(dx: inset, dy: inset),
                               cornerWidth: max(0, r-inset), cornerHeight: max(0, r-inset), transform: nil)
        }
        rim(bevelMask, width: 2.5)
        rim(lipMask, width: 0.8)
        if let mask = reflection.mask as? CAShapeLayer { rim(mask, width: 2.8) }
    }

    func reflectLineChange() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0.78, 0]
        let sweep = CABasicAnimation(keyPath: "locations")
        sweep.fromValue = [-0.4, -0.1, 0.2]
        sweep.toValue = [0.8, 1.1, 1.4]
        let group = CAAnimationGroup()
        group.animations = [fade, sweep]
        group.duration = 0.85
        reflection.add(group, forKey: "lineGlint")
    }
}
