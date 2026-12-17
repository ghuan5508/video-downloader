import Foundation
import Photos
import AVFoundation

/// Owns download tasks and parse history. Persisted as JSON in Documents
/// so tasks survive app restarts (interrupted ones come back as paused).
@MainActor
final class DownloadManager: ObservableObject {
    @Published private(set) var items: [DownloadItem] = []
    @Published private(set) var history: [HistoryEntry] = []
    /// Path text for the download-complete popup (pan downloads).
    @Published var completionNotice: String? = nil

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var taskGenerations: [UUID: Int] = [:]
    private var chunkProgress: [UUID: [Int: Int64]] = [:]
    private var lastProgressReport: [UUID: Date] = [:]
    private var lastProgressBytes: [UUID: Int64] = [:]
    private let itemsFile: URL
    private let historyFile: URL

    init() {
        let support = Helpers.appSupportDirectory
        itemsFile = support.appendingPathComponent("downloads.json")
        historyFile = support.appendingPathComponent("history.json")
        migrateLegacyFiles()
        load()
    }

    /// Move pre-existing Documents/Downloads + JSON into the new layout
    /// so the Files app only shows 网盘下载文件.
    private func migrateLegacyFiles() {
        if UserDefaults.standard.bool(forKey: "legacyMigrationDone") { return }
        UserDefaults.standard.set(true, forKey: "legacyMigrationDone")
        let fm = FileManager.default
        let docs = Helpers.documentsDirectory
        for name in ["downloads.json", "history.json"] {
            let old = docs.appendingPathComponent(name)
            let new = Helpers.appSupportDirectory.appendingPathComponent(name)
            if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) {
                try? fm.moveItem(at: old, to: new)
            } else if fm.fileExists(atPath: old.path) {
                try? fm.removeItem(at: old)
            }
        }
        let oldDownloads = docs.appendingPathComponent("Downloads", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(atPath: oldDownloads.path) {
            for name in files {
                let from = oldDownloads.appendingPathComponent(name)
                let to = Helpers.downloadsDirectory.appendingPathComponent(name)
                if !fm.fileExists(atPath: to.path) {
                    try? fm.moveItem(at: from, to: to)
                } else {
                    let renamed = Helpers.downloadsDirectory
                        .appendingPathComponent("旧-\(name)")
                    try? fm.moveItem(at: from, to: renamed)
                }
            }
            if (try? fm.contentsOfDirectory(atPath: oldDownloads.path))?.isEmpty == true {
                try? fm.removeItem(at: oldDownloads)
            }
        }
    }

    var activeCount: Int {
        items.filter { $0.isActive }.count
    }

    // MARK: - Persistence

    private func load() {
        if let data = try? Data(contentsOf: itemsFile),
           let decoded = try? JSONDecoder().decode([DownloadItem].self, from: data) {
            items = decoded.map { item in
                var copy = item
                if copy.state == .downloading || copy.state == .waiting {
                    copy.state = .paused
                    copy.speedBytesPerSecond = 0
                }
                return copy
            }
        }
        if let data = try? Data(contentsOf: historyFile),
           let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            history = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: itemsFile, options: .atomic)
        }
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: historyFile, options: .atomic)
        }
    }

    // MARK: - Adding tasks

    /// Returns a message to show the user, or nil when the task was added.
    func add(info: VideoInfo, format: VideoFormat, subfolder: String? = nil) -> String? {
        let duplicate = items.contains { item in
            item.downloadURLString == format.url.absoluteString
                && (item.isActive || item.state == .finished || item.state == .paused)
        }
        if duplicate {
            return "这个视频已经在下载列表里了，不用重复下"
        }
        if let size = format.sizeBytes, let free = Helpers.freeDiskSpace(), size > free {
            return "手机空间不够：需要约 \(Helpers.formatBytes(size))，只剩 \(Helpers.formatBytes(free))"
        }
        var item = DownloadItem(
            title: info.title,
            sourceName: info.sourceName,
            pageURLString: info.pageURL.absoluteString,
            downloadURLString: format.url.absoluteString,
            segmentURLStrings: format.segmentURLs.map { $0.absoluteString },
            audioURLString: format.audioURL?.absoluteString,
            qualityLabel: format.qualityLabel,
            fileExtension: format.fileExtension,
            isHLS: format.isHLS,
            headers: format.headers,
            totalBytes: format.sizeBytes ?? 0
        )
        item.saveSubfolder = subfolder
        let fileName = uniqueFileName(title: info.title, ext: format.fileExtension, subfolder: subfolder)
        item.localFileName = subfolder.map { "\($0)/\(fileName)" } ?? fileName
        if let subfolder {
            try? FileManager.default.createDirectory(
                at: Helpers.downloadsDirectory.appendingPathComponent(subfolder, isDirectory: true),
                withIntermediateDirectories: true)
        }
        items.insert(item, at: 0)
        if !PanPlatform.isPanLink(info.pageURL) {
            recordHistory(info: info)
        }
        save()
        start(id: item.id)
        return nil
    }

    private func uniqueFileName(title: String, ext: String, subfolder: String? = nil) -> String {
        let base = Helpers.sanitizeFileName(title)
        var name = "\(base).\(ext)"
        var counter = 2
        let dir = subfolder.map {
            Helpers.downloadsDirectory.appendingPathComponent($0, isDirectory: true)
        } ?? Helpers.downloadsDirectory
        while FileManager.default.fileExists(
                atPath: dir.appendingPathComponent(name).path)
            || items.contains(where: {
                $0.localFileName == (subfolder.map { "\($0)/\(name)" } ?? name)
            }) {
            name = "\(base) (\(counter)).\(ext)"
            counter += 1
        }
        return name
    }

    // MARK: - History

    func recordHistory(info: VideoInfo) {
        let entry = HistoryEntry(
            title: info.title,
            sourceName: info.sourceName,
            pageURLString: info.pageURL.absoluteString,
            coverURLString: info.coverURL?.absoluteString,
            kind: "video"
        )
        insertHistory(entry)
    }

    func recordPanHistory(title: String, sourceName: String, pageURL: URL) {
        let entry = HistoryEntry(
            title: title,
            sourceName: sourceName,
            pageURLString: pageURL.absoluteString,
            coverURLString: nil,
            kind: "pan"
        )
        insertHistory(entry)
    }

    private func insertHistory(_ entry: HistoryEntry) {
        history.removeAll { $0.pageURLString == entry.pageURLString }
        history.insert(entry, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        save()
    }

    func removeHistory(_ entry: HistoryEntry) {
        history.removeAll { $0.id == entry.id }
        save()
    }

    func clearHistory() {
        history = []
        save()
    }

    // MARK: - Task control

    func start(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if items[index].state == .finished { return }
        let previous = tasks[id]
        previous?.cancel()
        items[index].state = .downloading
        items[index].errorMessage = nil
        save()
        let generation = (taskGenerations[id] ?? 0) + 1
        taskGenerations[id] = generation
        tasks[id] = Task { [weak self] in
            // Wait for the previous run to fully exit before touching
            // the same file, so pause->resume cannot double-write.
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.runDownload(id: id, generation: generation)
        }
    }

    func pause(id: UUID) {
        tasks[id]?.cancel()
        update(id: id) { item in
            if item.state == .downloading || item.state == .waiting {
                item.state = .paused
            }
            item.speedBytesPerSecond = 0
        }
        save()
    }

    func resume(id: UUID) {
        start(id: id)
    }

    func retry(id: UUID) {
        start(id: id)
    }

    func cancel(id: UUID) {
        tasks[id]?.cancel()
        update(id: id) { item in
            item.state = .cancelled
            item.speedBytesPerSecond = 0
        }
        save()
    }

    func delete(id: UUID) {
        tasks[id]?.cancel()
        if let item = items.first(where: { $0.id == id }),
           let name = item.localFileName {
            try? FileManager.default.removeItem(
                at: Helpers.downloadsDirectory.appendingPathComponent(name))
        }
        try? FileManager.default.removeItem(at: partsDirectory(id: id))
        items.removeAll { $0.id == id }
        save()
    }

    /// Delete finished/cancelled records together with their files.
    /// Copies already saved to Photos are not affected.
    func clearFinished() {
        let ids = items
            .filter { $0.state == .finished || $0.state == .cancelled }
            .map { $0.id }
        for id in ids {
            delete(id: id)
        }
    }

    func fileURL(for item: DownloadItem) -> URL? {
        guard let name = item.localFileName else { return nil }
        let url = Helpers.downloadsDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Manual "save to Photos" for a finished item. Returns error text or nil.
    func saveToPhotos(id: UUID) async -> String? {
        guard let current = item(id: id), let fileURL = fileURL(for: current) else {
            return "文件不见了，可能已被删除"
        }
        do {
            try await saveVideoToPhotos(fileURL: fileURL)
            update(id: id) { $0.savedToPhotos = true }
            save()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Internals

    private func item(id: UUID) -> DownloadItem? {
        items.first { $0.id == id }
    }

    private func update(id: UUID, _ mutate: (inout DownloadItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        mutate(&items[index])
    }

    private func fail(id: UUID, message: String) {
        update(id: id) { item in
            item.state = .failed
            item.errorMessage = message
            item.speedBytesPerSecond = 0
        }
        save()
    }

    private func reportProgress(id: UUID, downloaded: Int64, total: Int64) {
        let now = Date()
        if let last = lastProgressReport[id], now.timeIntervalSince(last) < 0.4 {
            return
        }
        let elapsed = now.timeIntervalSince(lastProgressReport[id] ?? now.addingTimeInterval(-0.5))
        let previous = lastProgressBytes[id] ?? downloaded
        let speed = elapsed > 0 ? Double(max(0, downloaded - previous)) / elapsed : 0
        lastProgressReport[id] = now
        lastProgressBytes[id] = downloaded
        update(id: id) { item in
            item.downloadedBytes = downloaded
            if total > 0 { item.totalBytes = total }
            item.speedBytesPerSecond = speed
        }
    }

    private func runDownload(id: UUID, generation: Int) async {
        defer {
            if taskGenerations[id] == generation {
                tasks[id] = nil
            }
        }
        guard let current = item(id: id) else { return }
        do {
            if current.isHLS {
                try await downloadHLS(id: id)
            } else {
                try await downloadFile(id: id)
            }
            try Task.checkCancellation()
            if current.audioURLString != nil {
                await mergeAudio(id: id)
            }
            try Task.checkCancellation()
            guard item(id: id)?.state == .downloading else { return }
            await finishDownload(id: id)
        } catch is CancellationError {
            // pause()/cancel() already set the state.
            update(id: id) { $0.speedBytesPerSecond = 0 }
            save()
        } catch let error as ExtractError {
            fail(id: id, message: error.errorDescription ?? "下载失败")
        } catch let error as URLError {
            if error.code == .cancelled {
                update(id: id) { $0.speedBytesPerSecond = 0 }
                save()
            } else {
                fail(id: id, message: HTTP.friendly(error))
            }
        } catch {
            fail(id: id, message: "下载失败：\(error.localizedDescription)")
        }
    }

    /// Plain file download. Single-file downloads resume with HTTP Range;
    /// multi-segment downloads append each segment in order.
    private func downloadFile(id: UUID) async throws {
        guard let current = item(id: id), let fileName = current.localFileName else { return }
        let fileURL = Helpers.downloadsDirectory.appendingPathComponent(fileName)
        let urlStrings = current.segmentURLStrings.isEmpty
            ? [current.downloadURLString]
            : current.segmentURLStrings
        let singleFile = urlStrings.count == 1

        // Large single files download in parallel chunks (aria2-style)
        // so the connection can saturate the network when the server
        // allows it. Falls back to single-stream if Range is refused.
        if singleFile && current.totalBytes > 5 * 1024 * 1024 {
            let partsDir = partsDirectory(id: id)
            let hasParts = FileManager.default.fileExists(atPath: partsDir.path)
            if hasParts || fileSize(at: fileURL) == 0 {
                if try await downloadFileChunked(
                    id: id, current: current, fileURL: fileURL) {
                    return
                }
            }
        }

        var existingBytes = fileSize(at: fileURL)
        if !singleFile && existingBytes > 0 {
            try? FileManager.default.removeItem(at: fileURL)
            existingBytes = 0
        }
        var downloaded = existingBytes
        update(id: id) { $0.downloadedBytes = downloaded }

        for (segmentIndex, urlString) in urlStrings.enumerated() {
            try Task.checkCancellation()
            guard let url = URL(string: urlString) else {
                throw ExtractError.message("下载地址无效，重新解析一次试试")
            }
            var request = URLRequest(url: url, timeoutInterval: 60)
            for (key, value) in current.headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            if request.value(forHTTPHeaderField: "User-Agent") == nil {
                request.setValue(HTTP.desktopUA, forHTTPHeaderField: "User-Agent")
            }
            let resumeFrom = (singleFile && segmentIndex == 0) ? existingBytes : 0
            if resumeFrom > 0 {
                request.setValue("bytes=\(resumeFrom)-", forHTTPHeaderField: "Range")
            }

            let baseDownloaded = downloaded
            let result = try await SharedDownloader.shared.download(request: request) { [weak self] written, expected in
                Task { @MainActor in
                    guard let self else { return }
                    let total: Int64
                    if singleFile && expected > 0 {
                        total = resumeFrom > 0 ? baseDownloaded + expected : expected
                    } else {
                        total = self.item(id: id)?.totalBytes ?? 0
                    }
                    self.reportProgress(id: id, downloaded: baseDownloaded + written, total: total)
                }
            }

            if result.statusCode == 416 && resumeFrom > 0 {
                // Range beyond end: the file is already complete.
                try? FileManager.default.removeItem(at: result.tempURL)
                update(id: id) { item in
                    item.totalBytes = downloaded
                    item.downloadedBytes = downloaded
                }
                return
            }
            guard result.statusCode == 200 || result.statusCode == 206 else {
                try? FileManager.default.removeItem(at: result.tempURL)
                throw ExtractError.message(
                    "服务器返回 \(result.statusCode)，链接可能过期了，重新解析一次试试")
            }

            let tempSize = fileSize(at: result.tempURL)
            if singleFile && !(resumeFrom > 0 && result.statusCode == 206) {
                // Fresh download, or the server ignored our Range header.
                try? FileManager.default.removeItem(at: fileURL)
                try FileManager.default.moveItem(at: result.tempURL, to: fileURL)
                downloaded = tempSize
            } else {
                try appendFile(from: result.tempURL, to: fileURL)
                downloaded += tempSize
            }
            try? FileManager.default.removeItem(at: result.tempURL)
            let snapshot = downloaded
            update(id: id) { $0.downloadedBytes = snapshot }
            save()
        }

        let finalBytes = downloaded
        update(id: id) { item in
            item.downloadedBytes = finalBytes
            if item.totalBytes <= 0 { item.totalBytes = finalBytes }
            item.speedBytesPerSecond = 0
        }
        save()
    }

    private func partsDirectory(id: UUID) -> URL {
        Helpers.downloadsDirectory
            .appendingPathComponent(".parts-\(id.uuidString)", isDirectory: true)
    }

    /// Parallel chunked download. Returns false when the server does
    /// not honor Range requests, so the caller can fall back.
    private func downloadFileChunked(id: UUID, current: DownloadItem,
                                     fileURL: URL) async throws -> Bool {
        guard let url = URL(string: current.downloadURLString) else {
            throw ExtractError.message("下载地址无效，重新解析一次试试")
        }
        let total = current.totalBytes
        let partsDir = partsDirectory(id: id)
        try FileManager.default.createDirectory(
            at: partsDir, withIntermediateDirectories: true)
        // Chunk geometry is frozen in a manifest so resuming after a
        // thread-count change cannot splice wrong byte ranges.
        let manifestURL = partsDir.appendingPathComponent("manifest.json")
        struct Manifest: Codable {
            var total: Int64
            var chunkSize: Int64
            var chunkCount: Int
            var url: String
        }
        let chunkCount: Int
        let chunkSize: Int64
        if let data = try? Data(contentsOf: manifestURL),
           let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
           manifest.total == total, manifest.url == current.downloadURLString {
            chunkCount = manifest.chunkCount
            chunkSize = manifest.chunkSize
        } else {
            // Stale parts from another geometry/URL: discard.
            if let files = try? FileManager.default.contentsOfDirectory(atPath: partsDir.path) {
                for name in files where name.hasPrefix("part-") {
                    try? FileManager.default.removeItem(
                        at: partsDir.appendingPathComponent(name))
                }
            }
            let maxThreads = UserDefaults.standard.object(forKey: "maxThreads") as? Int ?? 128
            chunkCount = max(4, min(maxThreads, Int(total / (256 * 1024))))
            chunkSize = (total + Int64(chunkCount) - 1) / Int64(chunkCount)
            let manifest = Manifest(
                total: total, chunkSize: chunkSize,
                chunkCount: chunkCount, url: current.downloadURLString)
            if let data = try? JSONEncoder().encode(manifest) {
                try? data.write(to: manifestURL)
            }
        }

        var headers = current.headers
        if headers["User-Agent"] == nil {
            headers["User-Agent"] = HTTP.desktopUA
        }

        // Per-chunk downloaded bytes, for progress reporting.
        var chunkBytes: [Int: Int64] = [:]
        for index in 0..<chunkCount {
            chunkBytes[index] = fileSize(
                at: partsDir.appendingPathComponent("part-\(index)"))
        }
        chunkProgress[id] = chunkBytes
        reportProgress(
            id: id,
            downloaded: chunkBytes.values.reduce(0, +),
            total: total)

        // Probe Range support with a tiny request first, so a server
        // that ignores Range doesn't get chunkCount full downloads.
        var probeRequest = URLRequest(url: url, timeoutInterval: 30)
        for (key, value) in headers {
            probeRequest.setValue(value, forHTTPHeaderField: key)
        }
        probeRequest.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        if let (_, probeResponse) = try? await URLSession.shared.data(for: probeRequest),
           let http = probeResponse as? HTTPURLResponse,
           http.statusCode == 200 {
            return false
        }

        let rangeUnsupported = RangeUnsupportedFlag()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<chunkCount {
                let start = Int64(index) * chunkSize
                let end = min(total, start + chunkSize)
                let length = end - start
                let partURL = partsDir.appendingPathComponent("part-\(index)")
                let existing = fileSize(at: partURL)
                if existing >= length { continue }
                group.addTask { [weak self] in
                    var request = URLRequest(url: url, timeoutInterval: 60)
                    for (key, value) in headers {
                        request.setValue(value, forHTTPHeaderField: key)
                    }
                    request.setValue(
                        "bytes=\(start + existing)-\(end - 1)",
                        forHTTPHeaderField: "Range")
                    var result: SharedDownloader.Result?
                    var lastError: Error?
                    for attempt in 0..<3 {
                        do {
                            result = try await SharedDownloader.shared.download(request: request) { written, _ in
                                Task { @MainActor in
                                    guard let self else { return }
                                    self.chunkProgress[id, default: [:]][index] = existing + written
                                    let sum = self.chunkProgress[id]?.values.reduce(0, +) ?? 0
                                    self.reportProgress(id: id, downloaded: sum, total: total)
                                }
                            }
                            break
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            lastError = error
                            if attempt < 2 {
                                try? await Task.sleep(nanoseconds: UInt64(attempt + 1) * 1_000_000_000)
                            }
                        }
                    }
                    guard let result else {
                        throw lastError ?? ExtractError.message("分片下载失败，点继续可以接着下")
                    }
                    if result.statusCode == 200 {
                        // Server ignored Range: chunked mode cannot work.
                        try? FileManager.default.removeItem(at: result.tempURL)
                        await rangeUnsupported.set()
                        return
                    }
                    guard result.statusCode == 206 || result.statusCode == 416 else {
                        try? FileManager.default.removeItem(at: result.tempURL)
                        throw ExtractError.message(
                            "服务器返回 \(result.statusCode)，链接可能过期了，重新解析一次试试")
                    }
                    if result.statusCode == 206 {
                        try self?.appendFile(from: result.tempURL, to: partURL)
                    }
                    try? FileManager.default.removeItem(at: result.tempURL)
                }
            }
            try await group.waitForAll()
        }
        chunkProgress[id] = nil

        if await rangeUnsupported.isSet {
            try? FileManager.default.removeItem(at: partsDir)
            return false
        }
        try Task.checkCancellation()

        // Verify and concatenate parts in order.
        var assembled: Int64 = 0
        for index in 0..<chunkCount {
            assembled += fileSize(at: partsDir.appendingPathComponent("part-\(index)"))
        }
        for index in 0..<chunkCount {
            let start = Int64(index) * chunkSize
            let expected = min(total, start + chunkSize) - start
            let actual = fileSize(at: partsDir.appendingPathComponent("part-\(index)"))
            guard actual == expected else {
                throw ExtractError.message("下载不完整，点继续可以接着下")
            }
        }
        guard assembled == total else {
            throw ExtractError.message("下载不完整，点继续可以接着下")
        }
        try? FileManager.default.removeItem(at: fileURL)
        for index in 0..<chunkCount {
            try appendFile(
                from: partsDir.appendingPathComponent("part-\(index)"),
                to: fileURL)
        }
        try? FileManager.default.removeItem(at: partsDir)
        update(id: id) { item in
            item.downloadedBytes = total
            item.speedBytesPerSecond = 0
        }
        save()
        return true
    }

    /// HLS (m3u8): download segments in order and concatenate into a .ts.
    private func downloadHLS(id: UUID) async throws {
        guard let current = item(id: id), let fileName = current.localFileName,
              let playlistURL = URL(string: current.downloadURLString) else { return }
        let fileURL = Helpers.downloadsDirectory.appendingPathComponent(fileName)

        let segments = try await resolveHLSSegments(
            playlistURL: playlistURL, headers: current.headers)
        if segments.isEmpty {
            throw ExtractError.message("这个 m3u8 里没找到视频分片")
        }

        var startIndex = current.hlsSegmentIndex
        if startIndex < 0 || startIndex > segments.count {
            startIndex = 0
        }
        if startIndex == 0 {
            try? FileManager.default.removeItem(at: fileURL)
        }
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            startIndex = 0
        }
        update(id: id) { item in
            item.hlsSegmentCount = segments.count
            item.hlsSegmentIndex = startIndex
        }
        save()

        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()

        var downloaded = fileSize(at: fileURL)
        for index in startIndex..<segments.count {
            try Task.checkCancellation()
            var request = URLRequest(url: segments[index], timeoutInterval: 60)
            for (key, value) in current.headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            if request.value(forHTTPHeaderField: "User-Agent") == nil {
                request.setValue(HTTP.desktopUA, forHTTPHeaderField: "User-Agent")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw ExtractError.message("分片下载失败（\(http.statusCode)），链接可能过期了")
            }
            try handle.write(contentsOf: data)
            downloaded += Int64(data.count)
            let doneIndex = index + 1
            let snapshot = downloaded
            update(id: id) { item in
                item.hlsSegmentIndex = doneIndex
                item.downloadedBytes = snapshot
            }
            save()
        }

        let finalBytes = downloaded
        update(id: id) { item in
            item.totalBytes = finalBytes
            item.downloadedBytes = finalBytes
            item.speedBytesPerSecond = 0
        }
        save()
    }

    private func resolveHLSSegments(playlistURL: URL, headers: [String: String]) async throws -> [URL] {
        let (data, _) = try await HTTP.data(for: playlistURL, headers: headers)
        guard let text = String(data: data, encoding: .utf8) else {
            throw ExtractError.message("m3u8 内容读不懂")
        }
        if text.contains("#EXT-X-KEY") && !text.contains("METHOD=NONE") {
            throw ExtractError.message("这是加密的流媒体（DRM），没法直接下载")
        }
        var bestVariant: (bandwidth: Int, url: URL)? = nil
        var pendingBandwidth: Int? = nil
        var segmentURLs: [URL] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-STREAM-INF") {
                pendingBandwidth = parseBandwidth(line)
                continue
            }
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }
            guard let resolved = URL(string: line, relativeTo: playlistURL)?.absoluteURL else {
                continue
            }
            if let bandwidth = pendingBandwidth {
                if bestVariant == nil || bandwidth > bestVariant!.bandwidth {
                    bestVariant = (bandwidth, resolved)
                }
                pendingBandwidth = nil
            } else {
                segmentURLs.append(resolved)
            }
        }
        if let variant = bestVariant {
            return try await resolveHLSSegments(playlistURL: variant.url, headers: headers)
        }
        return segmentURLs
    }

    private func parseBandwidth(_ line: String) -> Int {
        guard let range = line.range(of: "BANDWIDTH=") else { return 0 }
        let digits = line[range.upperBound...].prefix { $0.isNumber }
        return Int(digits) ?? 0
    }

    /// Download the separate audio track and mux it into the video file
    /// (YouTube HD). On failure the silent video is kept with a note.
    private func mergeAudio(id: UUID) async {
        guard let current = item(id: id), let fileName = current.localFileName,
              let audioString = current.audioURLString,
              let audioURL = URL(string: audioString) else { return }
        let fileURL = Helpers.downloadsDirectory.appendingPathComponent(fileName)
        let audioTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-\(id.uuidString).m4a")
        let mergedTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("merged-\(id.uuidString).mp4")
        do {
            var request = URLRequest(url: audioURL, timeoutInterval: 120)
            for (key, value) in current.headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            let (tempURL, _) = try await URLSession.shared.download(for: request)
            try? FileManager.default.removeItem(at: audioTemp)
            try FileManager.default.moveItem(at: tempURL, to: audioTemp)

            let videoAsset = AVURLAsset(url: fileURL)
            let audioAsset = AVURLAsset(url: audioTemp)
            let composition = AVMutableComposition()
            guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
                  let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first,
                  let compVideo = composition.addMutableTrack(
                      withMediaType: .video,
                      preferredTrackID: kCMPersistentTrackID_Invalid),
                  let compAudio = composition.addMutableTrack(
                      withMediaType: .audio,
                      preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ExtractError.message("合并声音失败")
            }
            let duration = try await videoAsset.load(.duration)
            let audioDuration = try await audioAsset.load(.duration)
            try compVideo.insertTimeRange(
                CMTimeRange(start: .zero, duration: duration), of: videoTrack, at: .zero)
            try compAudio.insertTimeRange(
                CMTimeRange(start: .zero, duration: min(duration, audioDuration)),
                of: audioTrack, at: .zero)
            compVideo.preferredTransform = try await videoTrack.load(.preferredTransform)

            try? FileManager.default.removeItem(at: mergedTemp)
            guard let export = AVAssetExportSession(
                asset: composition, presetName: AVAssetExportPresetPassthrough) else {
                throw ExtractError.message("合并声音失败")
            }
            export.outputURL = mergedTemp
            export.outputFileType = .mp4
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                export.exportAsynchronously { continuation.resume() }
            }
            guard export.status == .completed else {
                throw ExtractError.message("合并声音失败")
            }
            try FileManager.default.removeItem(at: fileURL)
            try FileManager.default.moveItem(at: mergedTemp, to: fileURL)
            update(id: id) { $0.downloadedBytes = fileSize(at: fileURL) }
        } catch {
            update(id: id) {
                $0.errorMessage = "声音合并失败，保存的是无声版。重新解析下载一次试试"
            }
        }
        try? FileManager.default.removeItem(at: audioTemp)
        try? FileManager.default.removeItem(at: mergedTemp)
    }

    private func finishDownload(id: UUID) async {
        guard let current = item(id: id), let fileName = current.localFileName else { return }
        let fileURL = Helpers.downloadsDirectory.appendingPathComponent(fileName)
        var savedToPhotos = false
        var note: String? = nil
        let saveToPhotos = UserDefaults.standard.object(forKey: "saveToPhotos") as? Bool ?? true
        let photoCompatible = ["mp4", "mov", "m4v"].contains(current.fileExtension.lowercased())
        if saveToPhotos && photoCompatible {
            do {
                try await saveVideoToPhotos(fileURL: fileURL)
                savedToPhotos = true
            } catch {
                note = "存相册失败，文件保留在 App 里，点分享可导出。原因：\(error.localizedDescription)"
            }
        } else if saveToPhotos && !photoCompatible {
            note = "这个格式（\(current.fileExtension)）相册不支持，文件保留在 App 里，点分享可导出"
        }
        update(id: id) { item in
            item.state = .finished
            item.finishedAt = Date()
            item.savedToPhotos = savedToPhotos
            item.errorMessage = note ?? item.errorMessage
            item.speedBytesPerSecond = 0
            if item.totalBytes <= 0 {
                item.totalBytes = item.downloadedBytes
            }
        }
        if let subfolder = current.saveSubfolder,
           !UserDefaults.standard.bool(forKey: "hidePanPathNotice") {
            completionNotice = "文件已保存到：文件 App → 我的 iPhone → 万能下载 → 网盘下载文件 → \(subfolder) → \((fileName as NSString).lastPathComponent)"
        }
        save()
    }

    private func saveVideoToPhotos(fileURL: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ExtractError.message("相册权限没开，去 设置 > 万能下载 > 照片 里允许")
        }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
        }
    }

    private func fileSize(at url: URL) -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else {
            return 0
        }
        return size.int64Value
    }

    nonisolated private func appendFile(from source: URL, to destination: URL) throws {
        if !FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.copyItem(at: source, to: destination)
            return
        }
        let readHandle = try FileHandle(forReadingFrom: source)
        let writeHandle = try FileHandle(forWritingTo: destination)
        defer {
            try? readHandle.close()
            try? writeHandle.close()
        }
        try writeHandle.seekToEnd()
        while true {
            let chunk = readHandle.readData(ofLength: 1024 * 1024)
            if chunk.isEmpty { break }
            try writeHandle.write(contentsOf: chunk)
        }
    }
}

/// Shared download session: one URLSession for every chunk instead of
/// one per chunk (hundreds of sessions blow up memory at high thread
/// counts: "Cannot allocate memory").
final class SharedDownloader: NSObject, URLSessionDownloadDelegate {
    static let shared = SharedDownloader()

    struct Result {
        let tempURL: URL
        let statusCode: Int
        let expectedLength: Int64
    }

    private struct Handler {
        var progress: (Int64, Int64) -> Void
        var continuation: CheckedContinuation<Result, Error>
    }

    private var handlers: [Int: Handler] = [:]
    private let lock = NSLock()
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost =
            UserDefaults.standard.object(forKey: "maxThreads") as? Int ?? 128
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    func download(request: URLRequest,
                  progress: @escaping (Int64, Int64) -> Void) async throws -> Result {
        if Task.isCancelled {
            throw CancellationError()
        }
        let task = session.downloadTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Result, Error>) in
                lock.lock()
                handlers[task.taskIdentifier] = Handler(progress: progress, continuation: cont)
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func takeHandler(_ task: URLSessionTask) -> Handler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers.removeValue(forKey: task.taskIdentifier)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        lock.lock()
        let handler = handlers[downloadTask.taskIdentifier]
        lock.unlock()
        handler?.progress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let handler = takeHandler(downloadTask) else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let expected = downloadTask.response?.expectedContentLength ?? -1
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            handler.continuation.resume(returning: Result(
                tempURL: dest, statusCode: status, expectedLength: expected))
        } catch {
            handler.continuation.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let error else { return }
        takeHandler(task)?.continuation.resume(throwing: error)
    }
}

/// Thread-safe flag for chunked downloads.
actor RangeUnsupportedFlag {
    private(set) var isSet = false
    func set() { isSet = true }
}
