import SwiftUI

// Kleine Schicht, die macOS (AppKit) und iOS/iPadOS (UIKit) vereinheitlicht.
// Gemeinsamer Code nutzt PlatformImage, Clipboard und Image(platform:) statt NSImage/NSPasteboard.
#if canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#else
import UIKit
typealias PlatformImage = UIImage
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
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
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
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
