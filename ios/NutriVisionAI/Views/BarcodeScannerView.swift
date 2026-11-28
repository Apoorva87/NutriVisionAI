// BarcodeScannerView — VisionKit DataScannerViewController wrapper for live barcode scanning.
// Always shows a Cancel button, and explains (with a Settings link) when the
// camera can't be used instead of presenting a dead black screen.

import AVFoundation
import SwiftUI
import VisionKit

struct BarcodeScannerView: View {
    @Binding var scannedBarcode: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private enum ScannerState: Equatable {
        case checking
        case ready
        case denied
        case unavailable(String)
    }

    @State private var state: ScannerState = .checking

    /// Whether this device's hardware can run the live scanner at all
    /// (used to decide whether to offer the "Scan Barcode" entry point).
    static var isSupported: Bool {
        DataScannerViewController.isSupported
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch state {
            case .checking:
                ProgressView()
                    .tint(.white)
            case .ready:
                DataScannerRepresentable(
                    onScan: { value in
                        scannedBarcode = value
                        dismiss()
                    },
                    onError: handleScannerError
                )
                .ignoresSafeArea()

                Text("Point the camera at a barcode")
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 32)
                    .allowsHitTesting(false)
            case .denied:
                unavailableView(
                    title: "Camera Access Needed",
                    message: "Allow camera access in Settings to scan barcodes.",
                    showSettings: true
                )
            case .unavailable(let message):
                unavailableView(
                    title: "Scanner Unavailable",
                    message: message,
                    showSettings: false
                )
            }
        }
        .overlay(alignment: .topLeading) {
            Button {
                dismiss()
            } label: {
                Label("Cancel", systemImage: "xmark")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
            }
            .padding(.leading, 16)
            .padding(.top, 8)
            .accessibilityLabel("Close barcode scanner")
        }
        .task { await checkAccess() }
    }

    private func unavailableView(title: String, message: String, showSettings: Bool) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "camera.fill")
                .foregroundStyle(.white)
        } description: {
            Text(message)
                .foregroundStyle(.white.opacity(0.8))
        } actions: {
            if showSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(url) }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
            }
        }
    }

    private func checkAccess() async {
        guard DataScannerViewController.isSupported else {
            state = .unavailable("This device doesn't support live barcode scanning.")
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            // isAvailable stays false until the user answers the permission prompt.
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else {
                state = .denied
                return
            }
        case .denied, .restricted:
            state = .denied
            return
        default:
            break
        }
        state = DataScannerViewController.isAvailable
            ? .ready
            : .unavailable("The camera is unavailable right now (it may be restricted or in use).")
    }

    private func handleScannerError(_ error: Error) {
        if case .cameraRestricted? = error as? DataScannerViewController.ScanningUnavailable {
            state = .denied
        } else {
            state = .unavailable("Couldn't start the scanner: \(error.localizedDescription)")
        }
    }
}

// MARK: - DataScanner wrapper

private struct DataScannerRepresentable: UIViewControllerRepresentable {
    let onScan: (String) -> Void
    let onError: (Error) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.parent = self
        guard !scanner.isScanning, !context.coordinator.didFailToStart else { return }
        do {
            try scanner.startScanning()
        } catch {
            context.coordinator.didFailToStart = true
            // Defer: state changes aren't allowed during a view update.
            DispatchQueue.main.async { onError(error) }
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var parent: DataScannerRepresentable
        var didFailToStart = false
        private var hasScanned = false

        init(_ parent: DataScannerRepresentable) {
            self.parent = parent
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems where report(item) { return }
        }

        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            _ = report(item)
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            parent.onError(error)
        }

        /// Reports the first barcode payload once; returns true if this item was consumed.
        private func report(_ item: RecognizedItem) -> Bool {
            guard !hasScanned,
                  case .barcode(let barcode) = item,
                  let value = barcode.payloadStringValue else { return false }
            hasScanned = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            parent.onScan(value)
            return true
        }
    }
}
