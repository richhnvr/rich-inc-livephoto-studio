import CoreGraphics
@preconcurrency import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO

public final class FilterEngine: @unchecked Sendable {
    public static let shared = FilterEngine()

    public let ciContext: CIContext
    public let srgbColorSpace: CGColorSpace

    private init() {
        let working = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpaceCreateDeviceRGB()
        let output = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        self.srgbColorSpace = output
        self.ciContext = CIContext(options: [
            .workingColorSpace: working,
            .outputColorSpace: output,
            .useSoftwareRenderer: false
        ])
    }

    /// Computes output pixel dimensions after applying global `crop` aspect ratio and `resolution`.
    public func outputSize(for naturalSize: CGSize, crop: CropTransform, resolution: ResolutionPreset) -> CGSize {
        let cropped = croppedExtentSize(for: naturalSize, crop: crop)
        return resolution.targetSize(for: cropped)
    }

    public func croppedExtentSize(for naturalSize: CGSize, crop: CropTransform) -> CGSize {
        var w = max(2.0, naturalSize.width)
        var h = max(2.0, naturalSize.height)
        if abs(crop.quarterTurns) % 2 == 1 {
            swap(&w, &h)
        }
        let baseRect = CGRect(x: 0, y: 0, width: w, height: h)
        let cropRect = computeCropRect(in: baseRect, crop: crop)
        return CGSize(width: max(2.0, cropRect.width), height: max(2.0, cropRect.height))
    }

    /// Converts an AVAssetTrack `preferredTransform` into CoreImage Y-up coordinate space and normalizes origin to (0,0).
    public func orientVideoImage(_ image: CIImage, preferredTransform: CGAffineTransform) -> CIImage {
        if preferredTransform.isIdentity {
            return normalizeOrigin(image)
        }
        let ciT = CGAffineTransform(
            a: preferredTransform.a,
            b: -preferredTransform.b,
            c: -preferredTransform.c,
            d: preferredTransform.d,
            tx: 0,
            ty: 0
        )
        return normalizeOrigin(image.transformed(by: ciT))
    }

    /// Applies full non-destructive geometry (crop, rotate, perspective) + filter & adjustment pipeline.
    public func apply(to input: CIImage, state: EditState) -> CIImage {
        var img = normalizeOrigin(input)

        // 0. Geometrie: Quarter turns, Flips, Rotation, Perspective Tilt, Crop
        if !state.crop.isIdentity {
            img = applyGeometry(to: img, crop: state.crop)
        }

        let extent = img.extent

        // 1. Named Filter Preset blended with filterIntensity
        if state.filterPreset != .original && state.filterIntensity > 0.001 {
            let presetResult = applyPreset(state.filterPreset, to: img, extent: extent)
            if state.filterIntensity >= 0.999 {
                img = presetResult
            } else {
                let blend = CIFilter.dissolveTransition()
                blend.inputImage = img
                blend.targetImage = presetResult
                blend.time = Float(state.filterIntensity)
                if let out = blend.outputImage {
                    img = out.cropped(to: extent)
                }
            }
        }

        // 2. Licht: Exposure
        if abs(state.exposure) > 0.001 {
            let expFilter = CIFilter.exposureAdjust()
            expFilter.inputImage = img
            expFilter.ev = Float(state.exposure)
            if let out = expFilter.outputImage { img = out.cropped(to: extent) }
        }

        // 3. Licht & Farbe: Brightness, Contrast, Saturation
        if abs(state.brightness) > 0.001 || abs(state.contrast - 1.0) > 0.001 || abs(state.saturation - 1.0) > 0.001 {
            let cc = CIFilter.colorControls()
            cc.inputImage = img
            cc.brightness = Float(state.brightness)
            cc.contrast = Float(state.contrast)
            cc.saturation = Float(state.saturation)
            if let out = cc.outputImage { img = out.cropped(to: extent) }
        }

        // 4. Licht: Highlights & Shadows
        if abs(state.highlights - 1.0) > 0.001 || abs(state.shadows) > 0.001 {
            let hs = CIFilter.highlightShadowAdjust()
            hs.inputImage = img
            hs.highlightAmount = Float(state.highlights)
            hs.shadowAmount = Float(state.shadows)
            if let out = hs.outputImage { img = out.cropped(to: extent) }
        }

        // 5. Licht: Exact Black Point remapping via linear CIColorMatrix + CIColorClamp
        if state.blackPoint > 0.001 {
            let bp = CGFloat(min(state.blackPoint, 0.45))
            let gain = 1.0 / max(1.0 - bp, 0.05)
            let bias = -bp * gain
            let cm = CIFilter.colorMatrix()
            cm.inputImage = img
            cm.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
            cm.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
            cm.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
            cm.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            cm.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)
            if let out = cm.outputImage {
                let clamp = CIFilter.colorClamp()
                clamp.inputImage = out
                clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
                clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
                img = (clamp.outputImage ?? out).cropped(to: extent)
            }
        }

        // 6. Farbe: Vibrance
        if abs(state.vibrance) > 0.001 {
            let vib = CIFilter.vibrance()
            vib.inputImage = img
            vib.amount = Float(state.vibrance)
            if let out = vib.outputImage { img = out.cropped(to: extent) }
        }

        // 7. Farbe: Warmth & Tint
        if abs(state.warmth) > 0.001 || abs(state.tint) > 0.001 {
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = img
            temp.neutral = CIVector(x: 6500, y: 0)
            let targetK = 6500.0 + state.warmth * 2200.0
            temp.targetNeutral = CIVector(x: targetK, y: state.tint)
            if let out = temp.outputImage { img = out.cropped(to: extent) }
        }

        // 8. Schwarzweiß-Mix + Silbertöne
        if state.bwMixIntensity > 0.001 {
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = img
            if var bwImg = mono.outputImage?.cropped(to: extent) {
                if state.silverTone > 0.001 {
                    bwImg = applySilverFinish(to: bwImg, strength: state.silverTone, extent: extent)
                }
                if state.bwMixIntensity >= 0.999 {
                    img = bwImg
                } else {
                    let mix = CIFilter.dissolveTransition()
                    mix.inputImage = img
                    mix.targetImage = bwImg
                    mix.time = Float(state.bwMixIntensity)
                    if let out = mix.outputImage { img = out.cropped(to: extent) }
                }
            }
        } else if state.silverTone > 0.001 {
            img = applySilverFinish(to: img, strength: state.silverTone, extent: extent)
        }

        // 9. Details: Sharpen
        if state.sharpness > 0.001 {
            let sharp = CIFilter.sharpenLuminance()
            sharp.inputImage = img
            sharp.sharpness = Float(state.sharpness)
            if let out = sharp.outputImage { img = out.cropped(to: extent) }
        }

        // 10. Details: Vignette
        if state.vignette > 0.001 {
            let vig = CIFilter.vignette()
            vig.inputImage = img
            vig.intensity = Float(state.vignette)
            vig.radius = 1.6
            if let out = vig.outputImage { img = out.cropped(to: extent) }
        }

        return img.cropped(to: extent)
    }

    // MARK: - Live Export Quality & Resolution Simulation

    /// Downscales and applies bitrate-calibrated lossy compression so 240p..4K and 1..35 Mbps visibly show in preview.
    public func applyExportPreviewSimulation(to image: CIImage, state: EditState, fps: Double) -> CIImage {
        let src = normalizeOrigin(image)
        let targetSize = state.resolution.targetSize(for: src.extent.size)
        let simSize: CGSize
        if targetSize.width <= src.extent.width || targetSize.height <= src.extent.height {
            simSize = targetSize
        } else {
            simSize = src.extent.size
        }

        let scaled = scale(src, to: simSize)
        let effectiveFPS = max(15.0, min(60.0, fps))
        let pixelsPerSec = max(Double(targetSize.width * targetSize.height) * effectiveFPS, 1.0)
        let bpp = (state.bitrateMbps * 1_000_000.0) / pixelsPerSec

        let norm = max(0.0, min(1.0, (log10(max(bpp, 0.004)) + 2.3) / 1.9))
        let jpegQuality = CGFloat(0.06 + 0.90 * pow(norm, 0.85))

        let options: [CIImageRepresentationOption: Any] = [
            CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): jpegQuality
        ]
        if let jpegData = ciContext.jpegRepresentation(of: scaled, colorSpace: srgbColorSpace, options: options),
           let decoded = CIImage(data: jpegData) {
            return normalizeOrigin(decoded)
        }
        return scaled
    }

    // MARK: - Geometry Pipeline (Crop, Rotate, Perspective)

    private func applyGeometry(to input: CIImage, crop: CropTransform) -> CIImage {
        var img = normalizeOrigin(input)

        // 1. Quarter turns (90° steps) + flips
        let turns = ((crop.quarterTurns % 4) + 4) % 4
        if turns != 0 {
            let angle = CGFloat(-turns) * (.pi / 2.0)
            img = normalizeOrigin(img.transformed(by: CGAffineTransform(rotationAngle: angle)))
        }
        if crop.flipHorizontal || crop.flipVertical {
            let sx: CGFloat = crop.flipHorizontal ? -1.0 : 1.0
            let sy: CGFloat = crop.flipVertical ? -1.0 : 1.0
            let cx = img.extent.midX
            let cy = img.extent.midY
            let t = CGAffineTransform(translationX: cx, y: cy)
                .scaledBy(x: sx, y: sy)
                .translatedBy(x: -cx, y: -cy)
            img = normalizeOrigin(img.transformed(by: t))
        }

        let baseRect = img.extent
        let w = baseRect.width
        let h = baseRect.height
        guard w > 4 && h > 4 else { return img }

        // 2. Perspective viewing angle (tiltX / tiltY) & fine rotation
        let hasRot = abs(crop.rotationDeg) > 0.01
        let hasTilt = abs(crop.tiltX) > 0.01 || abs(crop.tiltY) > 0.01

        if hasRot {
            let rad = CGFloat(crop.rotationDeg * .pi / 180.0)
            let cx = w * 0.5
            let cy = h * 0.5
            let c = abs(cos(rad))
            let s = abs(sin(rad))
            let autoZoom = max(c + s * (h / w), c + s * (w / h))
            let clamped = img.clampedToExtent()
            let t = CGAffineTransform(translationX: cx, y: cy)
                .scaledBy(x: autoZoom, y: autoZoom)
                .rotated(by: -rad)
                .translatedBy(x: -cx, y: -cy)
            img = clamped.transformed(by: t).cropped(to: baseRect)
        }

        if hasTilt {
            let finiteImg = normalizeOrigin(img)
            let fw = finiteImg.extent.width
            let fh = finiteImg.extent.height
            let normX = CGFloat(max(-30.0, min(30.0, crop.tiltX)) / 30.0)
            let normY = CGFloat(max(-30.0, min(30.0, crop.tiltY)) / 30.0)

            let topInsetX = normY > 0 ? normY * fw * 0.22 : 0
            let botInsetX = normY < 0 ? (-normY) * fw * 0.22 : 0

            let leftInsetY = normX > 0 ? normX * fh * 0.22 : 0
            let rightInsetY = normX < 0 ? (-normX) * fh * 0.22 : 0

            let persp = CIFilter.perspectiveTransform()
            persp.inputImage = finiteImg
            persp.topLeft = CGPoint(x: topInsetX, y: fh - leftInsetY)
            persp.topRight = CGPoint(x: fw - topInsetX, y: fh - rightInsetY)
            persp.bottomRight = CGPoint(x: fw - botInsetX, y: rightInsetY)
            persp.bottomLeft = CGPoint(x: botInsetX, y: leftInsetY)

            if let warped = persp.outputImage {
                let minX = max(topInsetX, botInsetX)
                let maxX = fw - max(topInsetX, botInsetX)
                let minY = max(leftInsetY, rightInsetY)
                let maxY = fh - max(leftInsetY, rightInsetY)
                let safeRect = CGRect(x: minX, y: minY, width: max(16, maxX - minX), height: max(16, maxY - minY))
                let cropped = normalizeOrigin(warped.cropped(to: safeRect))
                // Fill back to full canvas dimensions without introducing black letterbox bars on asymmetric tilt
                img = stretchFill(cropped, to: CGSize(width: fw, height: fh))
            }
        }

        // 3. Aspect ratio + free margins + zoom + pan crop
        let cropRect = computeCropRect(in: img.extent, crop: crop)
        img = img.cropped(to: cropRect)
        return normalizeOrigin(img)
    }

    private func computeCropRect(in rect: CGRect, crop: CropTransform) -> CGRect {
        let w = rect.width
        let h = rect.height

        var subW = w
        var subH = h

        if crop.aspectPreset == .free {
            let l = CGFloat(min(0.45, max(0.0, crop.cropLeft)))
            let r = CGFloat(min(0.45, max(0.0, crop.cropRight)))
            let t = CGFloat(min(0.45, max(0.0, crop.cropTop)))
            let b = CGFloat(min(0.45, max(0.0, crop.cropBottom)))
            let x0 = rect.minX + w * l
            let y0 = rect.minY + h * b
            let cw = max(16.0, w * (1.0 - l - r))
            let ch = max(16.0, h * (1.0 - t - b))
            return applyZoomAndPan(base: CGRect(x: x0, y: y0, width: cw, height: ch), bounds: rect, crop: crop)
        } else if let targetRatio = crop.aspectPreset.ratioValue {
            let curRatio = Double(w / max(h, 1.0))
            if curRatio > targetRatio {
                subH = h
                subW = h * CGFloat(targetRatio)
            } else {
                subW = w
                subH = w / CGFloat(targetRatio)
            }
        }

        let centered = CGRect(
            x: rect.minX + (w - subW) * 0.5,
            y: rect.minY + (h - subH) * 0.5,
            width: subW,
            height: subH
        )
        return applyZoomAndPan(base: centered, bounds: rect, crop: crop)
    }

    private func applyZoomAndPan(base: CGRect, bounds: CGRect, crop: CropTransform) -> CGRect {
        let z = CGFloat(max(1.0, min(3.0, crop.zoom)))
        let zw = max(16.0, base.width / z)
        let zh = max(16.0, base.height / z)
        let maxShiftX = max(0.0, (bounds.width - zw) * 0.5)
        let maxShiftY = max(0.0, (bounds.height - zh) * 0.5)
        let cx = base.midX + CGFloat(crop.offsetX) * 2.0 * maxShiftX
        let cy = base.midY - CGFloat(crop.offsetY) * 2.0 * maxShiftY
        let clampedX = min(max(bounds.minX, cx - zw * 0.5), bounds.maxX - zw)
        let clampedY = min(max(bounds.minY, cy - zh * 0.5), bounds.maxY - zh)
        return CGRect(x: clampedX, y: clampedY, width: zw, height: zh).integral
    }

    // MARK: - Presets

    private func applyPreset(_ preset: FilterPreset, to input: CIImage, extent: CGRect) -> CIImage {
        switch preset {
        case .original:
            return input

        case .bw:
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = input
            guard let monoOut = mono.outputImage?.cropped(to: extent) else { return input }
            let cc = CIFilter.colorControls()
            cc.inputImage = monoOut
            cc.contrast = 1.08
            return cc.outputImage?.cropped(to: extent) ?? monoOut

        case .rio:
            var out = input
            let tc = CIFilter.toneCurve()
            tc.inputImage = out
            tc.point0 = CGPoint(x: 0.0, y: 0.055)
            tc.point1 = CGPoint(x: 0.25, y: 0.285)
            tc.point2 = CGPoint(x: 0.50, y: 0.545)
            tc.point3 = CGPoint(x: 0.75, y: 0.795)
            tc.point4 = CGPoint(x: 1.0, y: 0.985)
            if let o = tc.outputImage { out = o.cropped(to: extent) }

            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = out
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: 7750, y: 14)
            if let o = temp.outputImage { out = o.cropped(to: extent) }

            let cm = CIFilter.colorMatrix()
            cm.inputImage = out
            cm.rVector = CIVector(x: 1.05, y: 0, z: 0, w: 0)
            cm.gVector = CIVector(x: 0, y: 1.01, z: 0, w: 0)
            cm.bVector = CIVector(x: 0, y: 0, z: 0.93, w: 0)
            cm.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            cm.biasVector = CIVector(x: 0.016, y: 0.005, z: 0.018, w: 0)
            if let o = cm.outputImage { out = o.cropped(to: extent) }

            let vib = CIFilter.vibrance()
            vib.inputImage = out
            vib.amount = 0.55
            if let o = vib.outputImage { out = o.cropped(to: extent) }

            let cc = CIFilter.colorControls()
            cc.inputImage = out
            cc.saturation = 1.24
            cc.contrast = 1.08
            cc.brightness = 0.025
            if let o = cc.outputImage { out = o.cropped(to: extent) }

            let bloom = CIFilter.bloom()
            bloom.inputImage = out
            bloom.radius = 10.0
            bloom.intensity = 0.14
            if let bloomed = bloom.outputImage?.cropped(to: extent) {
                let mix = CIFilter.dissolveTransition()
                mix.inputImage = out
                mix.targetImage = bloomed
                mix.time = 0.35
                if let o = mix.outputImage { out = o.cropped(to: extent) }
            }

            return out

        case .silvertone:
            let tonal = CIFilter.photoEffectTonal()
            tonal.inputImage = input
            let base = tonal.outputImage?.cropped(to: extent) ?? input
            return applySilverFinish(to: base, strength: 0.85, extent: extent)

        case .noir:
            let f = CIFilter.photoEffectNoir()
            f.inputImage = input
            return f.outputImage?.cropped(to: extent) ?? input

        case .vivid:
            var out = input
            let vib = CIFilter.vibrance()
            vib.inputImage = out
            vib.amount = 0.55
            if let o = vib.outputImage { out = o.cropped(to: extent) }
            let cc = CIFilter.colorControls()
            cc.inputImage = out
            cc.saturation = 1.15
            cc.contrast = 1.10
            return cc.outputImage?.cropped(to: extent) ?? out

        case .dramatic:
            var out = input
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = out
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: 5900, y: -4)
            if let o = temp.outputImage { out = o.cropped(to: extent) }
            let cc = CIFilter.colorControls()
            cc.inputImage = out
            cc.saturation = 0.72
            cc.contrast = 1.22
            cc.brightness = -0.02
            return cc.outputImage?.cropped(to: extent) ?? out
        }
    }

    private func applySilverFinish(to input: CIImage, strength: Double, extent: CGRect) -> CIImage {
        var out = input

        let monoTint = CIFilter.colorMonochrome()
        monoTint.inputImage = out
        monoTint.color = CIColor(red: 0.86, green: 0.89, blue: 0.94, alpha: 1.0)
        monoTint.intensity = Float(0.30 * strength)
        if let o = monoTint.outputImage { out = o.cropped(to: extent) }

        let tc = CIFilter.toneCurve()
        tc.inputImage = out
        tc.point0 = CGPoint(x: 0.0, y: 0.0)
        tc.point1 = CGPoint(x: 0.25, y: 0.23)
        tc.point2 = CGPoint(x: 0.52, y: 0.55)
        tc.point3 = CGPoint(x: 0.75, y: min(0.84, 0.78 + 0.05 * strength))
        tc.point4 = CGPoint(x: 1.0, y: 1.0)
        if let o = tc.outputImage { out = o.cropped(to: extent) }

        let cc = CIFilter.colorControls()
        cc.inputImage = out
        cc.contrast = Float(1.0 + 0.14 * strength)
        cc.brightness = Float(0.03 * strength)
        return cc.outputImage?.cropped(to: extent) ?? out
    }

    private func normalizeOrigin(_ image: CIImage) -> CIImage {
        if abs(image.extent.origin.x) < 0.01 && abs(image.extent.origin.y) < 0.01 {
            return image
        }
        return image.transformed(by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y))
    }

    private func stretchFill(_ image: CIImage, to targetSize: CGSize) -> CIImage {
        let srcSize = image.extent.size
        guard srcSize.width > 0 && srcSize.height > 0, targetSize.width > 0 && targetSize.height > 0 else { return image }
        let sx = targetSize.width / srcSize.width
        let sy = targetSize.height / srcSize.height
        return normalizeOrigin(image)
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .cropped(to: CGRect(origin: .zero, size: targetSize))
    }

    public func scale(_ image: CIImage, to targetSize: CGSize) -> CIImage {
        let srcSize = image.extent.size
        guard srcSize.width > 0 && srcSize.height > 0, targetSize.width > 0 && targetSize.height > 0 else { return image }
        let s = min(targetSize.width / srcSize.width, targetSize.height / srcSize.height)
        let scaledW = srcSize.width * s
        let scaledH = srcSize.height * s
        let dx = (targetSize.width - scaledW) * 0.5
        let dy = (targetSize.height - scaledH) * 0.5
        let translated = normalizeOrigin(image)
            .transformed(by: CGAffineTransform(scaleX: s, y: s))
            .transformed(by: CGAffineTransform(translationX: dx, y: dy))
        let targetRect = CGRect(origin: .zero, size: targetSize)
        if abs(scaledW - targetSize.width) < 1.5 && abs(scaledH - targetSize.height) < 1.5 {
            return translated.cropped(to: targetRect)
        }
        let bg = CIImage(color: .black).cropped(to: targetRect)
        return translated.composited(over: bg).cropped(to: targetRect)
    }

    public func renderCGImage(_ image: CIImage) -> CGImage? {
        ciContext.createCGImage(image, from: image.extent)
    }
}
