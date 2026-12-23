import SwiftUI
import AVFoundation

public struct QrScannerView: View {
    @Environment(\.dismiss) private var dismiss
    let onScanned: (String) -> Void
    @State private var permissionDenied = false

    public init(onScanned: @escaping (String) -> Void) {
        self.onScanned = onScanned
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if permissionDenied {
                    VStack(spacing: 12) {
                        Image(systemName: "camera.fill")
                            .font(.largeTitle)
                            .foregroundColor(.gray)
                        Text("需要相机权限以扫描电脑端连接二维码")
                            .foregroundColor(.white)
                            .font(.headline)
                        Text("请前往系统「设置 → NovaLink → 相机」中开启权限。")
                            .foregroundColor(.gray)
                            .font(.caption)
                    }
                    .padding()
                } else {
                    CameraQrPreview(onScanned: onScanned, onDenied: { permissionDenied = true })
                        .ignoresSafeArea()

                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(NovaTheme.cyan, lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                        Text("对准电脑端 NovaLink 二维码自动秒连")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.top, 18)
                        Spacer()
                    }
                }
            }
            .navigationTitle("扫码连接电脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(.white)
                }
            }
        }
    }
}

private struct CameraQrPreview: UIViewControllerRepresentable {
    let onScanned: (String) -> Void
    let onDenied: () -> Void

    func makeUIViewController(context: Context) -> QrCameraViewController {
        let vc = QrCameraViewController()
        vc.onScanned = onScanned
        vc.onDenied = onDenied
        return vc
    }

    func updateUIViewController(_ uiViewController: QrCameraViewController, context: Context) {}
}

private final class QrCameraViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScanned: ((String) -> Void)?
    var onDenied: (() -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmit = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.setupSession() }
                    else { self?.onDenied?() }
                }
            }
        default:
            DispatchQueue.main.async { [weak self] in self?.onDenied?() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.stopRunning()
            }
        }
    }

    private func setupSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            onDenied?()
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !didEmit,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let str = obj.stringValue, !str.isEmpty else { return }
        didEmit = true
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.impactOccurred()
        session.stopRunning()
        onScanned?(str)
    }
}
