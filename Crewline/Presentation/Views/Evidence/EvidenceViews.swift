import PhotosUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Evidence Gallery

public struct EvidenceGalleryView: View {
    let attachments: [Attachment]
    let onAddPhoto: () -> Void
    let onAddSignature: () -> Void
    let onDelete: (String) -> Void

    @State private var previewAttachment: Attachment?

    public init(
        attachments: [Attachment],
        onAddPhoto: @escaping () -> Void,
        onAddSignature: @escaping () -> Void,
        onDelete: @escaping (String) -> Void
    ) {
        self.attachments = attachments
        self.onAddPhoto = onAddPhoto
        self.onAddSignature = onAddSignature
        self.onDelete = onDelete
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CrewLayout.insetM) {
            HStack(spacing: CrewLayout.insetS) {
                Button("Add Photo", systemImage: "camera", action: onAddPhoto)
                    .buttonStyle(CrewButtonStyle(.outline))
                Button("Capture Signature", systemImage: "signature", action: onAddSignature)
                    .buttonStyle(CrewButtonStyle(.outline))
            }

            if attachments.isEmpty {
                CrewEmptyState(
                    icon: "photo.on.rectangle.angled",
                    title: "No evidence captured yet",
                    message: "Capture at least 1 photo and customer signature before closing the job."
                )
            } else {
                CrewCard {
                    VStack(alignment: .leading, spacing: CrewLayout.insetSM) {
                        Text("Captured Evidence (\(attachments.count))")
                            .crewTypography(.headline)
                        ForEach(attachments) { att in
                            HStack(spacing: CrewLayout.insetSM) {
                                thumbnailView(for: att)
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusSm))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusSm)
                                            .stroke(CrewColor.divider, lineWidth: 1)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(att.kind == .signature ? "Customer Signature" : "Inspection Photo")
                                        .crewTypography(.subhead)
                                        .fontWeight(.semibold)
                                    Text("\(att.bytes / 1024) KB • \(att.remoteURL == nil ? "Queued for upload" : "Synced")")
                                        .crewTypography(.caption1)
                                        .foregroundStyle(att.remoteURL == nil ? CrewColor.primary : CrewColor.success)
                                }

                                Spacer()

                                Button(role: .destructive) {
                                    onDelete(att.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(CrewColor.error)
                                }
                                .accessibilityLabel("Delete evidence")
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { previewAttachment = att }
                            if att.id != attachments.last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $previewAttachment) { att in
            NavigationStack {
                VStack(spacing: CrewLayout.insetM) {
                    if let uiImage = UIImage(contentsOfFile: att.localURL) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusLg))
                    } else {
                        CrewEmptyState(icon: "photo", title: "Preview unavailable", message: att.localURL)
                    }
                    if let signer = att.signerName {
                        Text("Signed by \(signer) (\(att.signerRole ?? "Customer"))")
                            .crewTypography(.subhead)
                    }
                    Spacer()
                }
                .padding()
                .navigationTitle(att.kind == .signature ? "Signature" : "Photo Evidence")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { previewAttachment = nil }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func thumbnailView(for att: Attachment) -> some View {
        let path = att.thumbURL ?? att.localURL
        if let img = UIImage(contentsOfFile: path) {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                CrewColor.surfaceHigh
                Image(systemName: att.kind == .signature ? "signature" : "photo")
                    .foregroundStyle(CrewColor.textSecondary)
            }
        }
    }
}

// MARK: - Photo Capture & Annotation

public struct PhotoCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    let workOrderID: String
    let onSave: (Attachment) async -> Void

    @State private var selectedItem: PhotosPickerItem?
    @State private var capturedImage: UIImage?
    @State private var showCamera = false
    @State private var annotationNote = ""
    @State private var strokes: [[CGPoint]] = []
    @State private var activeStroke: [CGPoint] = []
    @State private var errorMessage: String?

    public init(workOrderID: String, onSave: @escaping (Attachment) async -> Void) {
        self.workOrderID = workOrderID
        self.onSave = onSave
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: CrewLayout.insetM) {
                if let errorMessage {
                    CrewErrorBanner(title: "Storage Error", message: errorMessage)
                }

                if let image = capturedImage {
                    ZStack(alignment: .bottomLeading) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusLg))
                            .overlay(
                                Canvas { context, _ in
                                    for stroke in strokes + [activeStroke] {
                                        var path = Path()
                                        guard let first = stroke.first else { continue }
                                        path.move(to: first)
                                        for pt in stroke.dropFirst() { path.addLine(to: pt) }
                                        context.stroke(path, with: .color(CrewColor.accent), lineWidth: 3)
                                    }
                                }
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { value in activeStroke.append(value.location) }
                                        .onEnded { _ in
                                            strokes.append(activeStroke)
                                            activeStroke = []
                                        }
                                )
                            )
                    }
                    .frame(maxHeight: 360)

                    CrewTextField(title: "Annotation Callout", placeholder: "e.g., Oil seep at discharge flange", text: $annotationNote)

                    HStack {
                        Button("Clear Markup") {
                            strokes.removeAll()
                            annotationNote = ""
                        }
                        .buttonStyle(CrewButtonStyle(.outline))

                        Button("Save Evidence") {
                            savePhoto(image)
                        }
                        .buttonStyle(CrewButtonStyle(.primary))
                    }
                } else {
                    CrewEmptyState(
                        icon: "camera.viewfinder",
                        title: "Capture Inspection Photo",
                        message: "Take a photo with the camera, pick from your library, or capture a simulated field frame in Simulator."
                    )

                    VStack(spacing: CrewLayout.insetS) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button("Open Camera", systemImage: "camera") {
                                showCamera = true
                            }
                            .buttonStyle(CrewButtonStyle(.primary))
                        }

                        PhotosPicker(selection: $selectedItem, matching: .images) {
                            Label("Choose from Photo Library", systemImage: "photo.on.rectangle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(CrewButtonStyle(.outline))

                        Button("Capture Field Test Frame (Simulator)") {
                            capturedImage = renderSampleFieldPhoto()
                        }
                        .buttonStyle(CrewButtonStyle(.text))
                    }
                }
                Spacer()
            }
            .padding(CrewLayout.insetM)
            .navigationTitle("Photo Evidence")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: selectedItem) { _, newItem in
                Task {
                    if let data = try? await newItem?.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        capturedImage = img
                    }
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker { img in
                    capturedImage = img
                }
            }
        }
    }

    private func savePhoto(_ baseImage: UIImage) {
        guard AttachmentStorage.hasSufficientDiskSpace() else {
            errorMessage = "Device storage is full. Free up at least 25 MB before saving evidence."
            return
        }
        let id = ULIDGenerator.generate()
        let overlayDict: [String: Any] = ["note": annotationNote, "strokeCount": strokes.count]
        let overlayData = try? JSONSerialization.data(withJSONObject: overlayDict)
        let overlayJSON = overlayData.flatMap { String(data: $0, encoding: .utf8) }

        do {
            let saved = try AttachmentStorage.saveCompressedPhoto(baseImage, attachmentID: id, quality: 0.72)
            let att = Attachment(
                id: id,
                workOrderID: workOrderID,
                kind: .photo,
                localURL: saved.fileURL.path,
                thumbURL: saved.thumbURL.path,
                annotatedOverlayJSON: overlayJSON,
                width: saved.width,
                height: saved.height,
                bytes: saved.bytes
            )
            Task {
                await onSave(att)
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func renderSampleFieldPhoto() -> UIImage {
        let size = CGSize(width: 800, height: 600)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor(red: 0.14, green: 0.18, blue: 0.24, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.10, green: 0.45, blue: 0.91, alpha: 1).setStroke()
            ctx.cgContext.setLineWidth(6)
            ctx.cgContext.stroke(CGRect(x: 60, y: 60, width: 680, height: 480))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 32),
                .foregroundColor: UIColor.white
            ]
            ("Crewline Compressor Inspection Frame\n\(DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium))" as NSString)
                .draw(in: CGRect(x: 90, y: 220, width: 620, height: 140), withAttributes: attrs)
        }
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onImage(img)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Signature Canvas (PRD §12 Privacy Redaction in App Switcher)

public struct SignatureCanvasView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let workOrderID: String
    let onSave: (Attachment) async -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var activeStroke: [CGPoint] = []
    @State private var signerName = ""
    @State private var signerRole = "Site Supervisor"
    @State private var canvasSize = CGSize(width: 340, height: 220)
    @State private var errorMessage: String?

    public init(workOrderID: String, onSave: @escaping (Attachment) async -> Void) {
        self.workOrderID = workOrderID
        self.onSave = onSave
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                VStack(spacing: CrewLayout.insetM) {
                    if let errorMessage {
                        CrewErrorBanner(title: "Signature Error", message: errorMessage)
                    }

                    CrewTextField(title: "Signer Full Name", placeholder: "e.g., Samira Patel", text: $signerName)
                    CrewTextField(title: "Signing As", placeholder: "Site Supervisor / Customer", text: $signerRole)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Customer Sign-off Canvas")
                            .crewTypography(.caption1)
                            .foregroundStyle(CrewColor.textSecondary)

                        GeometryReader { geo in
                            ZStack {
                                RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd)
                                    .fill(CrewColor.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd)
                                            .stroke(CrewColor.divider, lineWidth: 1.5)
                                    )
                                if strokes.isEmpty && activeStroke.isEmpty {
                                    Text("Sign here with finger or Apple Pencil")
                                        .crewTypography(.footnote)
                                        .foregroundStyle(CrewColor.placeholder)
                                }
                                Canvas { context, _ in
                                    for stroke in strokes + [activeStroke] {
                                        var path = Path()
                                        guard let first = stroke.first else { continue }
                                        path.move(to: first)
                                        for pt in stroke.dropFirst() { path.addLine(to: pt) }
                                        context.stroke(path, with: .color(CrewColor.textPrimary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                                    }
                                }
                            }
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        activeStroke.append(value.location)
                                    }
                                    .onEnded { _ in
                                        if !activeStroke.isEmpty {
                                            strokes.append(activeStroke)
                                            activeStroke = []
                                        }
                                    }
                            )
                            .onAppear { canvasSize = geo.size }
                        }
                        .frame(height: 220)
                    }

                    HStack(spacing: CrewLayout.insetS) {
                        Button("Clear") {
                            strokes.removeAll()
                            activeStroke.removeAll()
                        }
                        .buttonStyle(CrewButtonStyle(.outline))

                        Button("Undo") {
                            _ = strokes.popLast()
                        }
                        .buttonStyle(CrewButtonStyle(.outline))
                        .disabled(strokes.isEmpty)
                    }

                    Button("Accept & Attach Signature") {
                        saveSignature()
                    }
                    .buttonStyle(CrewButtonStyle(.success))
                    .disabled(strokes.isEmpty || signerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Spacer()
                }
                .padding(CrewLayout.insetM)

                // Screenshot-redaction privacy overlay when backgrounded (PRD §12)
                if scenePhase != .active {
                    CrewColor.background
                        .ignoresSafeArea()
                        .overlay(
                            VStack(spacing: CrewLayout.insetS) {
                                Image(systemName: "lock.shield")
                                    .font(.largeTitle)
                                    .foregroundStyle(CrewColor.primary)
                                Text("Signature Protected")
                                    .crewTypography(.headline)
                            }
                        )
                }
            }
            .navigationTitle("Customer Signature")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func saveSignature() {
        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        let image = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))
            UIColor.black.setStroke()
            ctx.cgContext.setLineWidth(2.5)
            ctx.cgContext.setLineCap(.round)
            for stroke in strokes {
                guard let first = stroke.first else { continue }
                ctx.cgContext.move(to: first)
                for pt in stroke.dropFirst() { ctx.cgContext.addLine(to: pt) }
                ctx.cgContext.strokePath()
            }
        }

        guard let pngData = image.pngData() else {
            errorMessage = "Could not encode signature PNG."
            return
        }

        let id = ULIDGenerator.generate()
        do {
            let url = try AttachmentStorage.saveData(pngData, fileName: "\(id)_sig.png")
            let att = Attachment(
                id: id,
                workOrderID: workOrderID,
                kind: .signature,
                localURL: url.path,
                signerName: signerName.trimmingCharacters(in: .whitespacesAndNewlines),
                signerRole: signerRole,
                width: Int(canvasSize.width),
                height: Int(canvasSize.height),
                bytes: pngData.count
            )
            Task {
                await onSave(att)
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Labor & Parts Sheets

public struct TimeLoggerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var startedAt = Date().addingTimeInterval(-3600)
    @State private var minutes = 60
    @State private var note = ""
    let onSave: (Date, Int, String) async -> Void

    public var body: some View {
        NavigationStack {
            Form {
                DatePicker("Started At", selection: $startedAt)
                Stepper("Duration: \(minutes) minutes", value: $minutes, in: 15...600, step: 15)
                TextField("Work performed note…", text: $note, axis: .vertical)
                    .lineLimit(2...5)
            }
            .navigationTitle("Log Labor Time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await onSave(startedAt, minutes, note)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

public struct PartPickerView: View {
    @Environment(\.dismiss) private var dismiss
    let catalogItems: [CatalogItem]
    let onPick: (CatalogItem, Double) async -> Void

    @State private var selectedItem: CatalogItem?
    @State private var quantity: Double = 1

    public var body: some View {
        NavigationStack {
            Form {
                Section("Catalog Parts") {
                    ForEach(catalogItems) { item in
                        Button {
                            selectedItem = item
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.name)
                                        .foregroundStyle(CrewColor.textPrimary)
                                    Text("\(item.sku) • $\(String(format: "%.2f", item.unitCost)) / \(item.unit)")
                                        .crewTypography(.caption1)
                                        .foregroundStyle(CrewColor.textSecondary)
                                }
                                Spacer()
                                if selectedItem?.id == item.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(CrewColor.primary)
                                }
                            }
                        }
                    }
                }
                if selectedItem != nil {
                    Section("Quantity") {
                        Stepper("Qty: \(Int(quantity))", value: $quantity, in: 1...50, step: 1)
                    }
                }
            }
            .navigationTitle("Add Part")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let selectedItem else { return }
                        Task {
                            await onPick(selectedItem, quantity)
                            dismiss()
                        }
                    }
                    .disabled(selectedItem == nil)
                }
            }
        }
    }
}
