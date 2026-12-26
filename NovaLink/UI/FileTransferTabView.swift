import SwiftUI
import UniformTypeIdentifiers

/// 1:1 SwiftUI port of Android Tab 3 (跨端文件):
/// Target PC selector, Live Transfer Progress Card (% · done / total · MB/s),
/// Multi-file upload, Shared Files list with Emoji badges + Remove + Download, and Session Transfer Log.
public struct FileTransferTabView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var scheme

    @State private var sharedFiles: [RemoteSharedFile] = []
    @State private var statusText: String = "不限速批量互传 · 下载保存在「文件」App 或系统分享"
    @State private var isBusy: Bool = false
    @State private var transferTitle: String = ""
    @State private var transferProgress: TransferProgressInfo? = nil
    @State private var showFileImporter: Bool = false
    @State private var shareFileUrl: URL? = nil

    public init() {}

    private var availableHosts: [HostEndpoint] {
        var all: [HostEndpoint] = []
        var seen = Set<String>()
        for ep in (store.onlineHosts + store.savedHosts) where !ep.preferredHttpHost.isEmpty {
            if seen.insert(ep.stableKey).inserted { all.append(ep) }
        }
        return all
    }

    private var targetHost: HostEndpoint? {
        store.selectedTransferHost ?? availableHosts.first
    }

    public var body: some View {
        let dark = (scheme == .dark)
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                EditorialHeaderView(eyebrow: "NOVALINK · TRANSFER", title: "跨端文件")
                    .padding(.top, 4)

                // Card 1: 高速文件互传
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("高速文件互传")
                            .font(.system(size: 15.2, weight: .bold))
                            .foregroundColor(NovaTheme.textPrimary(dark: dark))
                        Spacer()
                        if !availableHosts.isEmpty {
                            Menu {
                                ForEach(availableHosts) { ep in
                                    Button("\(ep.displayTitle) (\(ep.preferredHttpHost))") {
                                        store.selectedTransferHost = ep
                                        Task { await refreshFiles() }
                                    }
                                }
                            } label: {
                                Text("切换电脑 ▾")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(NovaTheme.eyebrow(dark: dark))
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .contentShape(Capsule())
                                    .liquidGlassCapsule(interactive: true, tint: NovaTheme.accent(dark: dark).opacity(0.16))
                            }
                        }
                    }

                    Text(targetHost != nil ? "目标电脑：\(targetHost!.displayTitle) (\(targetHost!.preferredHttpHost))" : "目标电脑：未连接")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(NovaTheme.textPrimary(dark: dark))
                    Text(statusText)
                        .font(.system(size: 11.5))
                        .foregroundColor(NovaTheme.textSecondary(dark: dark))

                    // Live Transfer Progress Card
                    if let prog = transferProgress {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(transferTitle)
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(NovaTheme.textPrimary(dark: dark))
                                .lineLimit(1)
                            ProgressView(value: Double(prog.percent), total: 100.0)
                                .tint(NovaTheme.accent(dark: dark))
                            Text(prog.detailText)
                                .font(.system(size: 11))
                                .foregroundColor(NovaTheme.textSecondary(dark: dark))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .liquidGlassCard(cornerRadius: 14, isSubCard: true)
                    }

                    HStack(spacing: 10) {
                        Button { showFileImporter = true } label: {
                            Text("📤 发送文件到电脑")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(NovaTheme.primaryGradient).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.30), lineWidth: 0.8)))
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(targetHost == nil || isBusy)
                        .opacity(targetHost == nil || isBusy ? 0.55 : 1.0)

                        Button { Task { await refreshFiles() } } label: {
                            Text("↻ 刷新共享")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(NovaTheme.textPrimary(dark: dark))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .liquidGlassCard(cornerRadius: 14, isSubCard: true, interactive: true)
                        }
                        .buttonStyle(.plain)
                        .disabled(targetHost == nil || isBusy)
                        .opacity(targetHost == nil || isBusy ? 0.55 : 1.0)
                    }
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 20)

                // Card 2: 电脑共享文件
                VStack(alignment: .leading, spacing: 8) {
                    Text("电脑共享文件（\(sharedFiles.count)）")
                        .font(.system(size: 15.2, weight: .bold))
                        .foregroundColor(NovaTheme.textPrimary(dark: dark))

                    if sharedFiles.isEmpty {
                        Text("电脑端暂无共享文件")
                            .font(.system(size: 12.5))
                            .foregroundColor(NovaTheme.textSecondary(dark: dark))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 22)
                    } else {
                        ForEach(sharedFiles) { file in
                            HStack(spacing: 10) {
                                Text(file.emojiBadge)
                                    .font(.system(size: 20))
                                    .frame(width: 38, height: 38)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(NovaTheme.accentSoft(dark: dark)))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(NovaTheme.textPrimary(dark: dark))
                                        .lineLimit(1)
                                    Text("\(file.sizeText) · \(file.timestamp)")
                                        .font(.system(size: 11))
                                        .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                }
                                Spacer(minLength: 4)

                                Button("移除") {
                                    Task { await removeRemoteFile(file) }
                                }
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(NovaTheme.textSecondary(dark: dark))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(NovaTheme.pillBg(dark: dark)))

                                Button("下载") {
                                    Task { await download(file) }
                                }
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(NovaTheme.primaryGradient))
                            }
                            .padding(.horizontal, 11).padding(.vertical, 10)
                            .liquidGlassCard(cornerRadius: 12, isSubCard: true)
                        }
                    }
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 20)

                // Card 3: 最近传输记录
                VStack(alignment: .leading, spacing: 6) {
                    Text("最近传输记录")
                        .font(.system(size: 15.2, weight: .bold))
                        .foregroundColor(NovaTheme.textPrimary(dark: dark))

                    if store.transferLogs.isEmpty {
                        Text("暂无本次会话传输记录")
                            .font(.system(size: 12))
                            .foregroundColor(NovaTheme.textSecondary(dark: dark))
                            .padding(.vertical, 8)
                    } else {
                        ForEach(store.transferLogs) { log in
                            Text(log.text)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(NovaTheme.textSecondary(dark: dark))
                        }
                    }
                }
                .padding(16)
                .liquidGlassCard(cornerRadius: 20)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .novaTabScrollBottomPadding()
        }
        .novaSoftScrollEdges()
        .refreshable { await refreshFiles() }
        .task { await refreshFiles() }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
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

    private func refreshFiles() async {
        guard let ep = targetHost else {
            statusText = "请先在「设备」页连接或发现一台在线电脑"
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            sharedFiles = try await HostApiClient.listSharedFiles(from: ep, auth: ep.auth)
            statusText = "已同步 \(ep.displayTitle) 共享列表（\(sharedFiles.count) 个文件）"
        } catch {
            statusText = "拉取失败：\(error.localizedDescription)"
        }
    }

    private func removeRemoteFile(_ file: RemoteSharedFile) async {
        guard let ep = targetHost else { return }
        if await HostApiClient.removeSharedFile(from: ep, auth: ep.auth, fileId: file.id) {
            sharedFiles.removeAll { $0.id == file.id }
            store.appendTransferLog("已移除共享：\(file.name)")
        }
    }

    private func download(_ file: RemoteSharedFile) async {
        guard let ep = targetHost else { return }
        isBusy = true
        transferTitle = "⬇ 正在下载 \(file.name)"
        transferProgress = TransferProgressInfo(percent: 0, doneBytes: 0, totalBytes: file.size, bytesPerSec: 0)
        defer { isBusy = false; transferProgress = nil }
        do {
            let localUrl = try await HostApiClient.downloadSharedFile(from: ep, auth: ep.auth, file: file) { info in
                Task { @MainActor in transferProgress = info }
            }
            statusText = "下载完成：\(file.name)"
            store.appendTransferLog("下载完成：\(file.name) (\(file.sizeText))")
            shareFileUrl = localUrl
        } catch {
            statusText = "下载失败：\(error.localizedDescription)"
        }
    }

    private func upload(urls: [URL]) async {
        guard let ep = targetHost else { return }
        isBusy = true
        defer { isBusy = false; transferProgress = nil }
        var okCount = 0
        for (idx, url) in urls.enumerated() {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                let fSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                transferTitle = "⬆ 正在上传 (\(idx + 1)/\(urls.count)) \(url.lastPathComponent)"
                transferProgress = TransferProgressInfo(percent: 0, doneBytes: 0, totalBytes: fSize, bytesPerSec: 0)
                try await HostApiClient.uploadFile(to: ep, auth: ep.auth, fileName: url.lastPathComponent, fileUrl: url, fileSize: fSize) { info in
                    Task { @MainActor in transferProgress = info }
                }
                okCount += 1
                let szText = ByteCountFormatter.string(fromByteCount: fSize, countStyle: .file)
                store.appendTransferLog("上传完成：\(url.lastPathComponent) (\(szText))")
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
