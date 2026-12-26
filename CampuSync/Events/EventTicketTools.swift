import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI
import VisionKit

enum MemberBarcode {
    static func payload(code: String) -> String { "campusync:member:1:" + code }

    static func code(in payload: String) -> String? {
        let prefix = "campusync:member:1:"
        guard payload.hasPrefix(prefix) else { return nil }
        return normalizedCode(String(payload.dropFirst(prefix.count)))
    }

    static func normalizedCode(_ entry: String) -> String? {
        let code = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "").uppercased()
        guard code == MemberPass.sampleCode || (code.utf8.count == 16 && code.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0)
        })) else { return nil }
        return code
    }

    static func image(payload: String) -> CGImage? {
        let qr = CIFilter.qrCodeGenerator()
        qr.message = Data(payload.utf8)
        qr.correctionLevel = "M"
        guard let output = qr.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}

struct EventScannerSheet: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var camera = Camera.opening
    /// Called before the sheet closes, when someone would rather type the code.
    let typeCode: () -> Void
    let onScan: (String) -> Void

    private enum Camera: Equatable { case opening, ready, denied, unavailable(String) }

    var body: some View {
        NavigationStack {
            Group {
                switch camera {
                case .ready:
                    EventCodeScanner { value in
                        dismiss()
                        onScan(value)
                    } onFailure: { message in
                        camera = .unavailable(message)
                    }
                    .navigationTitle("Scan member pass").navigationBarTitleDisplayMode(.inline)
                case .opening:
                    VStack(spacing: 16) {
                        icon("camera")
                        ProgressView("Opening camera").tint(theme.accent).foregroundStyle(theme.ink)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.canvas.ignoresSafeArea())
                    .navigationTitle("Scan member pass").navigationBarTitleDisplayMode(.inline)
                case .denied:
                    withoutCamera("The camera is off.", "Turn on camera access for CampuSync in Settings, or type the code under the member’s QR code.")
                case .unavailable(let reason):
                    withoutCamera("No camera here.", reason)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task { await open() }
        }
    }

    private func open() async {
        #if DEBUG
        // The simulator has no camera to refuse.
        if ProcessInfo.processInfo.arguments.contains("-CampuSyncCameraDenied") { camera = .denied; return }
        #endif
        guard DataScannerViewController.isSupported else {
            camera = .unavailable("This device can’t scan passes. Type the code under the member’s QR code instead.")
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            camera = .denied
            return
        }
        camera = DataScannerViewController.isAvailable ? .ready
            : .unavailable("The camera can’t be used right now. Type the code under the member’s QR code instead.")
    }

    private func withoutCamera(_ title: String, _ detail: String) -> some View {
        AccountPage(title: title, detail: detail, navigationTitle: "Scan member pass") {
            icon("camera.fill").padding(.top, 24)
        } actions: {
            VStack(alignment: .leading, spacing: 6) {
                AccountAction("Type the code") {
                    typeCode()
                    dismiss()
                }
                if camera == .denied {
                    AccountTextAction("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            }
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 34, weight: .medium)).foregroundStyle(theme.accent)
            .frame(width: 88, height: 88)
            .background(theme.wash, in: .rect(cornerRadius: 24, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct EventCodeScanner: UIViewControllerRepresentable {
    var onScan: (String) -> Void
    var onFailure: (String) -> Void

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        let onFailure: (String) -> Void
        private var finished = false

        init(onScan: @escaping (String) -> Void, onFailure: @escaping (String) -> Void) {
            self.onScan = onScan
            self.onFailure = onFailure
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !finished else { return }
            for case .barcode(let barcode) in addedItems {
                guard let payload = barcode.payloadStringValue else { continue }
                finished = true
                scanner.stopScanning()
                onScan(payload)
                break
            }
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            onFailure("The camera stopped working. Type the code under the member’s QR code instead.")
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan, onFailure: onFailure)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        guard !scanner.isScanning else { return }
        do {
            try scanner.startScanning()
        } catch {
            Task { @MainActor in onFailure("The camera couldn’t start. Type the code under the member’s QR code instead.") }
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }
}
