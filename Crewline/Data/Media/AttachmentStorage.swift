import CoreGraphics
import Foundation
import ImageIO
import OSLog
#if canImport(UIKit)
import UIKit
#else
import CoreText
#endif

/// Handles disk pre-flight checks, compressed JPEG photo storage, 256×256 thumbnail generation,
/// and signature PNG persistence in the app sandbox (PRD §13 & Architecture §1.12).
public enum AttachmentStorage {
    private static let logger = Logger(subsystem: "io.crewline.app", category: "Media")

    public static var mediaDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CrewlineEvidence", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    public static func hasSufficientDiskSpace(minimumBytes: Int64 = 25 * 1024 * 1024) -> Bool {
        let url = mediaDirectory
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let available = values.volumeAvailableCapacityForImportantUsage else {
            return true
        }
        return available >= minimumBytes
    }

    public static func saveData(_ data: Data, fileName: String) throws -> URL {
        guard hasSufficientDiskSpace() else {
            throw DomainError.persistenceFailure("Insufficient disk space to save evidence.")
        }
        var target = mediaDirectory.appendingPathComponent(fileName)
        try data.write(to: target, options: [.atomic])
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? target.setResourceValues(resourceValues)
        return target
    }

    #if canImport(UIKit)
    public static func saveCompressedPhoto(_ image: UIImage, attachmentID: String, quality: CGFloat = 0.72) throws -> (fileURL: URL, thumbURL: URL, width: Int, height: Int, bytes: Int) {
        let maxDim: CGFloat = 1600
        let resized = resizeImageIfNeeded(image, maxDimension: maxDim)
        guard let jpegData = resized.jpegData(compressionQuality: min(max(quality, 0.5), 0.85)) else {
            throw DomainError.persistenceFailure("Failed to encode JPEG evidence.")
        }
        let fileURL = try saveData(jpegData, fileName: "\(attachmentID).jpg")

        let thumb = resizeImageIfNeeded(resized, maxDimension: 256)
        let thumbData = thumb.jpegData(compressionQuality: 0.65) ?? jpegData
        let thumbURL = try saveData(thumbData, fileName: "\(attachmentID)_thumb.jpg")

        return (
            fileURL: fileURL,
            thumbURL: thumbURL,
            width: Int(resized.size.width),
            height: Int(resized.size.height),
            bytes: jpegData.count
        )
    }

    public static func resizeImageIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let ratio = maxDimension / longest
        let targetSize = CGSize(width: floor(size.width * ratio), height: floor(size.height * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
    #endif
}

// MARK: - On-Device PDF Work Order Report Renderer (PRD FR-9 & Roadmap Phase 5)

public struct PDFReportRenderer: Sendable {

    public init() {}

    public func render(
        workOrder: WorkOrder,
        site: Site?,
        technicianName: String,
        template: InspectionTemplate?,
        responses: [InspectionResponse],
        laborEntries: [LaborEntry],
        partEntries: [PartEntry],
        attachments: [Attachment]
    ) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792) // US Letter

        #if canImport(UIKit)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        return renderer.pdfData { ctx in
            ctx.beginPage()
            drawReport(
                in: ctx.cgContext,
                pageRect: pageRect,
                beginNewPage: { ctx.beginPage() },
                workOrder: workOrder,
                site: site,
                technicianName: technicianName,
                template: template,
                responses: responses,
                laborEntries: laborEntries,
                partEntries: partEntries,
                attachments: attachments
            )
        }
        #else
        // CoreGraphics PDF fallback so unit tests verify PDF byte output headlessly on macOS
        let data = NSMutableData()
        var mediaBox = pageRect
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }
        cgContext.beginPDFPage(nil)
        drawReport(
            in: cgContext,
            pageRect: pageRect,
            beginNewPage: {
                cgContext.endPDFPage()
                cgContext.beginPDFPage(nil)
            },
            workOrder: workOrder,
            site: site,
            technicianName: technicianName,
            template: template,
            responses: responses,
            laborEntries: laborEntries,
            partEntries: partEntries,
            attachments: attachments
        )
        cgContext.endPDFPage()
        cgContext.closePDF()
        return data as Data
        #endif
    }

    private func drawReport(
        in context: CGContext,
        pageRect: CGRect,
        beginNewPage: () -> Void,
        workOrder: WorkOrder,
        site: Site?,
        technicianName: String,
        template: InspectionTemplate?,
        responses: [InspectionResponse],
        laborEntries: [LaborEntry],
        partEntries: [PartEntry],
        attachments: [Attachment]
    ) {
        let margin: CGFloat = 40
        let contentWidth = pageRect.width - margin * 2
        var cursorY: CGFloat = 48

        func ensureSpace(_ heightNeeded: CGFloat) {
            if cursorY + heightNeeded > pageRect.height - 50 {
                beginNewPage()
                cursorY = 48
            }
        }

        // Header Bar
        drawText("CREWLINE FIELD OPERATIONS REPORT", at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: true, color: CGColor(red: 0.10, green: 0.45, blue: 0.91, alpha: 1), in: context, pageHeight: pageRect.height)
        cursorY += 18
        drawText("\(workOrder.number) — \(workOrder.title)", at: CGPoint(x: margin, y: cursorY), fontSize: 18, bold: true, color: CGColor(gray: 0.12, alpha: 1), in: context, pageHeight: pageRect.height)
        cursorY += 24

        let dateStr = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short)
        let meta = "Status: \(workOrder.state.displayName)  •  Priority: \(workOrder.priority.displayName)  •  Tech: \(technicianName)  •  Generated: \(dateStr)"
        drawText(meta, at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: false, color: CGColor(gray: 0.37, alpha: 1), in: context, pageHeight: pageRect.height)
        cursorY += 16

        if let site {
            drawText("Site: \(site.name) — \(site.address) (Contact: \(site.contactName))", at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: false, color: CGColor(gray: 0.25, alpha: 1), in: context, pageHeight: pageRect.height)
            cursorY += 18
        }

        drawDivider(y: cursorY, margin: margin, width: contentWidth, in: context, pageHeight: pageRect.height)
        cursorY += 16

        // Checklist Section
        let responseMap = Dictionary(uniqueKeysWithValues: responses.map { ($0.itemID, $0.value) })
        if let template {
            drawText("Inspection Checklist: \(template.name) (v\(template.version))", at: CGPoint(x: margin, y: cursorY), fontSize: 13, bold: true, color: CGColor(gray: 0.12, alpha: 1), in: context, pageHeight: pageRect.height)
            cursorY += 20

            for section in template.sections {
                ensureSpace(36)
                drawText(section.title.uppercased(), at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: true, color: CGColor(red: 0.10, green: 0.45, blue: 0.91, alpha: 1), in: context, pageHeight: pageRect.height)
                cursorY += 16
                for item in section.items {
                    ensureSpace(22)
                    let ans = responseMap[item.id] ?? "—"
                    drawText("• \(item.prompt): \(ans)", at: CGPoint(x: margin + 8, y: cursorY), fontSize: 10, bold: false, color: CGColor(gray: 0.15, alpha: 1), in: context, pageHeight: pageRect.height)
                    cursorY += 15
                }
                cursorY += 6
            }
        }

        // Labor & Parts Summary
        ensureSpace(80)
        drawDivider(y: cursorY, margin: margin, width: contentWidth, in: context, pageHeight: pageRect.height)
        cursorY += 16
        let totalLaborMins = laborEntries.reduce(0) { $0 + $1.minutes }
        let totalLaborCost = laborEntries.reduce(0.0) { $0 + $1.totalCost }
        let totalPartsCost = partEntries.reduce(0.0) { $0 + $1.totalCost }
        let grandTotal = totalLaborCost + totalPartsCost

        drawText("Labor & Parts Summary", at: CGPoint(x: margin, y: cursorY), fontSize: 13, bold: true, color: CGColor(gray: 0.12, alpha: 1), in: context, pageHeight: pageRect.height)
        cursorY += 18
        drawText(String(format: "Labor: %d min ($%.2f)   •   Parts (%d items): $%.2f   •   Total: $%.2f", totalLaborMins, totalLaborCost, partEntries.count, totalPartsCost, grandTotal), at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: true, color: CGColor(gray: 0.18, alpha: 1), in: context, pageHeight: pageRect.height)
        cursorY += 22

        // Evidence & Signature Summary
        let photos = attachments.filter { $0.kind == .photo && $0.deletedAt == nil }
        let signature = attachments.first { $0.kind == .signature && $0.deletedAt == nil }

        ensureSpace(90)
        drawText("Evidence & Sign-off", at: CGPoint(x: margin, y: cursorY), fontSize: 13, bold: true, color: CGColor(gray: 0.12, alpha: 1), in: context, pageHeight: pageRect.height)
        cursorY += 18
        drawText("Attached Inspection Photos: \(photos.count)", at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: false, color: CGColor(gray: 0.25, alpha: 1), in: context, pageHeight: pageRect.height)
        cursorY += 16

        if let sig = signature {
            let signer = sig.signerName ?? "Customer Representative"
            let role = sig.signerRole ?? "Authorized Signer"
            drawText("Signed by: \(signer) (\(role)) at \(DateFormatter.localizedString(from: sig.createdAt, dateStyle: .short, timeStyle: .short))", at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: true, color: CGColor(red: 0.20, green: 0.66, blue: 0.33, alpha: 1), in: context, pageHeight: pageRect.height)
            cursorY += 18
            #if canImport(UIKit)
            if let sigData = try? Data(contentsOf: URL(fileURLWithPath: sig.localURL)),
               let sigImage = UIImage(data: sigData)?.cgImage {
                let sigBox = CGRect(x: margin, y: pageRect.height - cursorY - 64, width: 180, height: 60)
                context.saveGState()
                context.draw(sigImage, in: sigBox)
                context.restoreGState()
            }
            #endif
        } else {
            drawText("Customer Signature: Pending", at: CGPoint(x: margin, y: cursorY), fontSize: 10, bold: false, color: CGColor(gray: 0.5, alpha: 1), in: context, pageHeight: pageRect.height)
        }
    }

    private func drawDivider(y: CGFloat, margin: CGFloat, width: CGFloat, in context: CGContext, pageHeight: CGFloat) {
        context.saveGState()
        context.setStrokeColor(CGColor(gray: 0.85, alpha: 1))
        context.setLineWidth(0.75)
        let cgY = pageHeight - y
        context.move(to: CGPoint(x: margin, y: cgY))
        context.addLine(to: CGPoint(x: margin + width, y: cgY))
        context.strokePath()
        context.restoreGState()
    }

    private func drawText(_ text: String, at point: CGPoint, fontSize: CGFloat, bold: Bool, color: CGColor, in context: CGContext, pageHeight: CGFloat) {
        #if canImport(UIKit)
        let font = bold ? UIFont.boldSystemFont(ofSize: fontSize) : UIFont.systemFont(ofSize: fontSize)
        let uiColor = UIColor(cgColor: color)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: uiColor
        ]
        (text as NSString).draw(at: point, withAttributes: attrs)
        #else
        // CoreText/CoreGraphics drawing on macOS headless context
        context.saveGState()
        let fontName = (bold ? "Helvetica-Bold" : "Helvetica") as CFString
        let ctFont = CTFontCreateWithName(fontName, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let attrString = NSAttributedString(string: text, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrString)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: point.x, y: pageHeight - point.y - fontSize)
        CTLineDraw(line, context)
        context.restoreGState()
        #endif
    }
}
