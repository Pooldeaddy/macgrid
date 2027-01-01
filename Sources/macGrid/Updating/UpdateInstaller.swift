import AppKit
import CryptoKit
import Security

/// Downloads an update, verifies it and swaps the running bundle in place.
///
/// Trust chain, in order:
///  1. The feed carries the DMG's `sha256`, which catches corrupt or partial
///     downloads. It is not a proof of origin: the feed is not signed.
///  2. The staged copy must be macGrid, signed by the **same team** as the
///     running app, and be the version the feed announced. This is the real
///     gate: macGrid never overwrites itself with a bundle that isn't ours, nor
///     with an older build passed off as new.
///
/// Replacing the bundle keeps the Accessibility (TCC) grant because the
/// designated requirement of a Developer ID build is `identifier + team`, which
/// is identical across versions. (It did NOT survive with ad-hoc signatures,
/// whose requirement is the binary's cdhash.)
final class UpdateInstaller: NSObject {

    enum Stage {
        case downloading(fraction: Double)
        case verifying
        case installing
    }

    enum Failure: Error {
        case notWritable        // bundle lives somewhere we can't replace
        case untrusted          // we are not Developer ID signed: no trust anchor
        case download
        case checksum           // digest mismatch — treat as hostile
        case mount
        case appNotFound
        case signature          // downloaded app isn't signed by us
        case replace
        case cancelled

        /// Message shown to the user. Every case offers the manual route as a way out.
        var localizedMessage: String {
            switch self {
            case .notWritable: return L("update.error.notWritable")
            case .untrusted:   return L("update.error.untrusted")
            case .download:    return L("update.error.download")
            case .checksum:    return L("update.error.checksum")
            case .signature:   return L("update.error.signature")
            case .mount, .appNotFound, .replace: return L("update.error.install")
            case .cancelled:   return ""
            }
        }
    }

    private var session: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var info: UpdateInfo?
    private var onStage: ((Stage) -> Void)?
    private var onFinish: ((Result<Void, Failure>) -> Void)?
    /// `finish` and `cancel` arrive from different threads.
    private let lock = NSLock()
    private var cancelled = false

    // MARK: - Entry point

    /// True when an in-place update is possible at all. Checked before offering it.
    static var canInstallInPlace: Bool {
        preflight() == nil
    }

    /// Reasons we'd refuse before downloading anything.
    private static func preflight() -> Failure? {
        let bundle = Bundle.main.bundleURL
        // Gatekeeper runs quarantined apps from a read-only random path.
        if bundle.path.contains("/AppTranslocation/") { return .notWritable }
        // We must be able to swap the bundle and write next to it.
        let parent = bundle.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: bundle.path),
              FileManager.default.isWritableFile(atPath: parent.path) else { return .notWritable }
        // Without a team identifier we have nothing to check the update against.
        guard teamIdentifier(of: bundle) != nil else { return .untrusted }
        return nil
    }

    /// Download, verify and install `info`. Handlers run on the main thread.
    func install(_ info: UpdateInfo,
                 onStage: @escaping (Stage) -> Void,
                 completion: @escaping (Result<Void, Failure>) -> Void) {
        if let problem = Self.preflight() { completion(.failure(problem)); return }
        guard let url = URL(string: info.url) else { completion(.failure(.download)); return }

        self.info = info
        self.onStage = onStage
        self.onFinish = completion

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 600
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        onStage(.downloading(fraction: 0))
        let task = session.downloadTask(with: url)
        downloadTask = task
        task.resume()
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
        downloadTask?.cancel()
        finish(.failure(.cancelled))
    }

    private func finish(_ result: Result<Void, Failure>) {
        lock.lock()
        let handler = onFinish
        onFinish = nil
        lock.unlock()
        session?.invalidateAndCancel()
        session = nil
        DispatchQueue.main.async { handler?(result) }
    }

    private func stage(_ s: Stage) {
        DispatchQueue.main.async { [onStage] in onStage?(s) }
    }

    // MARK: - Install pipeline (off the main thread)

    private func process(downloadedTo temporary: URL) {
        guard let info else { finish(.failure(.download)); return }

        // The temporary file disappears when the delegate returns, so move it first.
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("macGrid-update-\(UUID().uuidString)", isDirectory: true)
        let dmg = work.appendingPathComponent("macGrid.dmg")
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: temporary, to: dmg)
        } catch {
            finish(.failure(.download)); return
        }

        // 1. Digest must match what the feed advertised.
        stage(.verifying)
        if let expected = info.sha256, !expected.isEmpty {
            guard let actual = Self.sha256(of: dmg),
                  actual.caseInsensitiveCompare(expected) == .orderedSame else {
                finish(.failure(.checksum)); return
            }
        }

        // 2. Mount and locate the app.
        guard let mountPoint = Self.mount(dmg) else { finish(.failure(.mount)); return }
        defer { Self.detach(mountPoint) }

        let bundleURL = Bundle.main.bundleURL
        let name = bundleURL.lastPathComponent
        var source = mountPoint.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: source.path) {
            let apps = (try? FileManager.default.contentsOfDirectory(at: mountPoint,
                                                                     includingPropertiesForKeys: nil))?
                .filter { $0.pathExtension == "app" } ?? []
            guard let first = apps.first else { finish(.failure(.appNotFound)); return }
            source = first
        }

        // 3. Stage it next to the current bundle (same volume, so the swap is atomic).
        stage(.installing)
        let fm = FileManager.default
        guard let stagingDir = try? fm.url(for: .itemReplacementDirectory,
                                           in: .userDomainMask,
                                           appropriateFor: bundleURL,
                                           create: true) else {
            finish(.failure(.replace)); return
        }
        defer { try? fm.removeItem(at: stagingDir) }
        let staged = stagingDir.appendingPathComponent(name)
        // ditto is the supported way to copy a signed bundle intact.
        guard Self.ditto(from: source, to: staged) else { finish(.failure(.replace)); return }

        // 4. Only now, with the real bytes on our disk: is this actually ours?
        guard let ourTeam = Self.teamIdentifier(of: bundleURL) else {
            finish(.failure(.untrusted)); return
        }
        guard Self.isValid(staged, signedBy: ourTeam),
              Self.version(of: staged) == info.version else {
            finish(.failure(.signature)); return
        }

        // 5. Atomic swap, unless the user backed out while we were verifying.
        lock.lock(); let stop = cancelled; lock.unlock()
        if stop { return }
        do {
            _ = try fm.replaceItemAt(bundleURL, withItemAt: staged,
                                     backupItemName: nil, options: [])
        } catch {
            NSLog("macGrid: update replace failed: \(error.localizedDescription)")
            finish(.failure(.replace)); return
        }
        finish(.success(()))
    }

    // MARK: - Helpers

    private static func sha256(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func teamIdentifier(of url: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return nil }
        var infoRef: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoRef) == errSecSuccess,
              let dict = infoRef as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Read from disk (not `Bundle`, which caches by path).
    private static func version(of app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        return NSDictionary(contentsOf: plist)?["CFBundleShortVersionString"] as? String
    }

    /// Full signature validation against "macGrid, signed by Apple-anchored cert of <team>".
    private static func isValid(_ url: URL, signedBy team: String) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return false }
        var requirement: SecRequirement?
        guard let identifier = Bundle.main.bundleIdentifier else { return false }
        let text = "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"" as CFString
        guard SecRequirementCreateWithString(text, [], &requirement) == errSecSuccess,
              let req = requirement else { return false }
        return SecStaticCodeCheckValidity(code,
                                          SecCSFlags(rawValue: kSecCSCheckAllArchitectures),
                                          req) == errSecSuccess
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String], output: Bool = false) -> (Int32, Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = output ? pipe : FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, Data()) }
        let data = output ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
        p.waitUntilExit()
        return (p.terminationStatus, data)
    }

    private static func ditto(from: URL, to: URL) -> Bool {
        run("/usr/bin/ditto", [from.path, to.path]).0 == 0
    }

    private static func mount(_ dmg: URL) -> URL? {
        let (status, data) = run("/usr/bin/hdiutil",
                                 ["attach", dmg.path, "-nobrowse", "-readonly", "-plist"],
                                 output: true)
        guard status == 0,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dict = plist as? [String: Any],
              let entities = dict["system-entities"] as? [[String: Any]] else { return nil }
        for entity in entities {
            if let point = entity["mount-point"] as? String, !point.isEmpty {
                return URL(fileURLWithPath: point)
            }
        }
        return nil
    }

    private static func detach(_ mountPoint: URL) {
        if run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-quiet"]).0 != 0 {
            run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-force", "-quiet"])
        }
    }

    /// Waits for this process to exit, then opens the (now updated) bundle.
    static func relaunch() {
        let path = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$0\""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, path]   // path as $0: no quoting problems
        try? p.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Download progress

extension UpdateInstaller: URLSessionDownloadDelegate {

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        stage(.downloading(fraction: Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // Runs on a background queue; the file is gone once we return.
        // An error page also "downloads" fine: don't mistake it for a bad DMG.
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            finish(.failure(.download)); return
        }
        process(downloadedTo: location)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return } // cancel() already reported
        NSLog("macGrid: update download failed: \(error.localizedDescription)")
        finish(.failure(.download))
    }
}
