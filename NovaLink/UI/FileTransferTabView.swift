import SwiftUI
import UniformTypeIdentifiers

public struct FileTransferTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var sharedFiles: [RemoteSharedFile] = []
    @State private var statusText: String = "下拉刷新获取电脑端共享文件"
    @State private var isBusy: Bool = false
    @State private var showFileImporter: Bool = false
    @State private var shareFileUrl: URL? = nil

    public init() {}

    private var targetHost: HostEndpoint? {
        store.selectedTransferHost ?? store.onlineHosts.first ?? store.savedHosts.first
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("NOVALINK · FILE TRANSFER")
                                .font(.caption2.weight(.bold))
                                .tracking(1.5)
                                .foregroundColor(NovaTheme.cyan)
                            Text("跨端文件传输")
                                .font(.system(size: 26, weight: .bold))
                        }

                        // Target PC selector
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: "desktopcomputer")
                                    .foregroundColor(NovaTheme.cyan)
                                Text(targetHost?.hostName ?? "未选择目标电脑")
                                    .font(.headline)
                                Spacer()
                                if !store.onlineHosts.isEmpty {
                                    Menu("切换电脑") {
                                        ForEach(store.onlineHosts) { ep in
                                            Button(ep.hostName) {
                                                store.selectedTransferHost = ep
                                                Task { await refreshFiles() }
                                            }
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                }
                            }

                            Text(statusText)
                                .font(.caption)
                                .foregroundColor(.secondary)

                            HStack(spacing: 10) {
                                Button {
                                    showFileImporter = true
                                } label: {
                                    Label("发送文件到电脑", systemImage: "arrow.up.doc.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(NovaTheme.primaryGradient))
                                }
                                .disabled(targetHost == nil || isBusy)

                                Button {
                                    Task { await refreshFiles() }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(11)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.16)))
                                }
                                .disabled(targetHost == nil || isBusy)
                            }
                        }
                        .padding(16)
                        .liquidGlassCard(cornerRadius: 18)

                        // PC shared files list
                        VStack(alignment: .leading, spacing: 10) {
                            Text("电脑端共享的文件（\(sharedFiles.count)）")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(.secondary)

                            if sharedFiles.isEmpty {
                                Text("在电脑端 NovaLink「文件传输」页拖入文件后，即可在此一键高速下载到 iPhone / iPad。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.vertical, 24)
                            } else {
                                ForEach(sharedFiles) { file in
                                    HStack {
                                        Image(systemName: "doc.fill")
                                            .foregroundColor(NovaTheme.cyan)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(file.name)
                                                .font(.subheadline.weight(.semibold))
                                                .lineLimit(1)
                                            Text("\(file.sizeText) · \(file.timestamp)")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        Button("下载") {
                                            Task { await download(file) }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                    }
                                    .padding(.vertical, 4)
                                    Divider()
                                }
                            }
                        }
                        .padding(16)
                        .liquidGlassCard(cornerRadius: 18)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await refreshFiles()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task {
                await refreshFiles()
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    Task { await upload(urls: urls) }
                }
            }
            .sheet(isPresented: Binding(get: { shareFileUrl != nil }, set: { if !$0 { shareFileUrl = nil } })) {
                if let url = shareFileUrl {
                    ActivityShareSheet(activityItems: [url])
                }
            }
        }
    }

    private func refreshFiles() async {
        guard let ep = targetHost else {
            statusText = "请先在「设备」页连接或发现一台在线电脑"
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            sharedFiles = try await HostApiClient.listSharedFiles(from: ep, auth: ep.auth)
            statusText = "已同步 \(ep.hostName) 共享列表（\(sharedFiles.count) 个文件）"
        } catch {
            statusText = "拉取失败：\(error.localizedDescription)"
        }
    }

    private func download(_ file: RemoteSharedFile) async {
        guard let ep = targetHost else { return }
        isBusy = true
        statusText = "正在下载 \(file.name)..."
        defer { isBusy = false }
        do {
            let localUrl = try await HostApiClient.downloadSharedFile(from: ep, auth: ep.auth, file: file)
            statusText = "下载完成：\(file.name)"
            shareFileUrl = localUrl
        } catch {
            statusText = "下载失败：\(error.localizedDescription)"
        }
    }

    private func upload(urls: [URL]) async {
        guard let ep = targetHost else { return }
        isBusy = true
        defer { isBusy = false }
        var okCount = 0
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                statusText = "正在上传 \(url.lastPathComponent)..."
                try await HostApiClient.uploadFile(to: ep, auth: ep.auth, fileName: url.lastPathComponent, fileData: data)
                okCount += 1
            } catch {
                statusText = "上传 \(url.lastPathComponent) 失败：\(error.localizedDescription)"
            }
        }
        if okCount > 0 {
            statusText = "已成功发送 \(okCount) 个文件至电脑接收目录！"
        }
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
