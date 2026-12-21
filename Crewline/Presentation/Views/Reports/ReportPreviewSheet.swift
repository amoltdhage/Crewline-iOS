import PDFKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public struct ReportPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let workOrderNumber: String
    let pdfData: Data
    @State private var showShareSheet = false

    public init(workOrderNumber: String, pdfData: Data) {
        self.workOrderNumber = workOrderNumber
        self.pdfData = pdfData
    }

    public var body: some View {
        NavigationStack {
            PDFKitView(data: pdfData)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("\(workOrderNumber) Report")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showShareSheet = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share PDF report")
                    }
                }
                .sheet(isPresented: $showShareSheet) {
                    ShareActivityView(items: [pdfData])
                }
        }
    }
}

private struct PDFKitView: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(data: data)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        uiView.document = PDFDocument(data: data)
    }
}

private struct ShareActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
