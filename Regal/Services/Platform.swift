import ImageIO
import SwiftUI

// Kleine Schicht, die macOS (AppKit) und iOS/iPadOS (UIKit) vereinheitlicht.
// Gemeinsamer Code nutzt PlatformImage, Clipboard und Image(platform:) statt NSImage/NSPasteboard.
#if canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
typealias PlatformStringDrawingOptions = NSString.DrawingOptions
#else
import UIKit
typealias PlatformImage = UIImage
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
typealias PlatformStringDrawingOptions = NSStringDrawingOptions
#endif

extension Image {
    init(platform image: PlatformImage) {
        #if canImport(AppKit)
        self.init(nsImage: image)
        #else
        self.init(uiImage: image)
        #endif
    }
}

/// Zwischenablage für Text.
enum Clipboard {
    static func copy(_ text: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }

    static func string() -> String? {
        #if canImport(AppKit)
        NSPasteboard.general.string(forType: .string)
        #else
        UIPasteboard.general.string
        #endif
    }
}

/// Zeichnen in einen PDF-Kontext (CGContext, Ursprung unten links) für Mac und iOS.
/// Auf iOS zeichnet UIKit mit dem Ursprung oben links; die Hilfen spiegeln deshalb pro Aufruf um die Mitte des Rechtecks.
enum PDFDraw {
    static func text(_ string: NSAttributedString, in rect: CGRect, ctx: CGContext) {
        let options: PlatformStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        #if canImport(AppKit)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        string.draw(with: rect, options: options)
        NSGraphicsContext.restoreGraphicsState()
        #else
        ctx.saveGState()
        ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        string.draw(with: rect, options: options, context: nil)
        UIGraphicsPopContext()
        ctx.restoreGState()
        #endif
    }

    static func image(_ image: PlatformImage, in rect: CGRect, ctx: CGContext) {
        #if canImport(AppKit)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()
        #else
        ctx.saveGState()
        ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        image.draw(in: rect)
        UIGraphicsPopContext()
        ctx.restoreGState()
        #endif
    }
}

enum ImageTools {
    /// Verkleinert ein Bild auf die Höhe `height` und liefert JPEG-Daten (für die Webseiten-Vorschau).
    static func thumbnailJPEG(_ data: Data, height: CGFloat, quality: Double) -> Data? {
        guard let image = PlatformImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let size = CGSize(width: image.size.width / image.size.height * height, height: height)
        #if canImport(AppKit)
        let small = NSImage(size: size)
        small.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        small.unlockFocus()
        guard let tiff = small.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .jpeg, properties: [.compressionFactor: quality])
        #else
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: quality) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        #endif
    }
}

extension ImageTools {
    /// Pixelgröße aus den Bilddaten (ohne AppKit/UIKit); nil, wenn es kein lesbares Bild ist.
    static func pixelSize(_ data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }

    /// Pixelgröße eines geladenen Bildes.
    static func pixelSize(of image: PlatformImage) -> CGSize? {
        #if canImport(AppKit)
        guard let rep = image.representations.first else { return nil }
        let w = rep.pixelsWide > 0 ? CGFloat(rep.pixelsWide) : image.size.width
        let h = rep.pixelsHigh > 0 ? CGFloat(rep.pixelsHigh) : image.size.height
        return CGSize(width: w, height: h)
        #else
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        #endif
    }

    /// Bild auf die Größe `size` (Pixel) bringen und als Daten liefern (TIFF auf dem Mac, PNG auf iOS).
    static func resizedData(_ image: PlatformImage, to size: CGSize) -> Data? {
        #if canImport(AppKit)
        let out = NSImage(size: size)
        out.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))
        out.unlockFocus()
        return out.tiffRepresentation
        #else
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        #endif
    }

    /// Bild aus der Zwischenablage als PNG.
    static func clipboardPNG() -> Data? {
        #if canImport(AppKit)
        guard let image = NSImage(pasteboard: .general), let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        #else
        return UIPasteboard.general.image?.pngData()
        #endif
    }
}

enum Platform {
    /// Öffnet eine Adresse im Standardprogramm (Browser, Systemeinstellungen …).
    static func open(_ url: URL) {
        #if canImport(AppKit)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }

    /// Kurzer Bestätigungston (nur Mac; auf iOS stattdessen Haptik).
    static func playPop() {
        #if canImport(AppKit)
        NSSound(named: "Pop")?.play()
        #else
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}
