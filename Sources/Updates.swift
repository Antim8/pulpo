import AppKit
import CryptoKit

/// Looks for a newer release on GitHub, only when the user asks for it.
/// Nothing is unpacked before its signature has been checked.
enum Updates {
    private static let latest = "https://api.github.com/repos/Antim8/pulpo/releases/latest"
    private static let downloads = "https://github.com/Antim8/pulpo/releases/download"
    private static let publicKey = "FZll6PU66CEAkJoj5yukvh+jwBlEzNrZH/67BSDfeCU="

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    @MainActor static func check() async {
        let current = version(of: .main)
        do {
            let newest = try await newest()
            guard isNewer(newest, than: current) else { _ = ask("Pulpo is up to date", "You have version \(current)."); return }
            guard ask("Pulpo \(newest) is available", "You have version \(current). Pulpo downloads the new one, checks that it is genuine and restarts.", "Update and Restart", "Later") else { return }
            try await install(newest)
            let fresh = NSWorkspace.OpenConfiguration()
            fresh.createsNewApplicationInstance = true
            _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: fresh)
            NSApp.terminate(nil)
        } catch {
            _ = ask("Pulpo couldn't update", error.localizedDescription)
        }
    }

    @MainActor private static func ask(_ title: String, _ text: String, _ buttons: String...) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for button in buttons { alert.addButton(withTitle: button) }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func newest() async throws -> String {
        struct Release: Decodable { let tag_name: String }
        let tag = try JSONDecoder().decode(Release.self, from: await get(latest)).tag_name
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    /// Downloads a version and puts it in the place of the running app.
    static func install(_ version: String) async throws {
        let app = Bundle.main.bundleURL, files = FileManager.default
        // macOS runs a freshly downloaded app from a read-only copy until it has been moved.
        guard !app.path.contains("/AppTranslocation/") else { throw Problem("Move Pulpo to the Applications folder first, then open it from there.") }
        let zip = try await get("\(downloads)/v\(version)/Pulpo.zip"), signature = try await get("\(downloads)/v\(version)/Pulpo.zip.sig")
        guard isGenuine(zip, signature, publicKey) else { throw Problem("The download is damaged or not genuine. Nothing was changed.") }

        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: folder) }
        let archive = folder.appendingPathComponent("Pulpo.zip"), new = folder.appendingPathComponent("Pulpo.app")
        try zip.write(to: archive)
        let unpack = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-x", "-k", archive.path, folder.path])
        unpack.waitUntilExit()
        // The signature also fits every older release, so the version inside counts, not the one on the page.
        guard unpack.terminationStatus == 0, let bundle = Bundle(url: new), bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              isNewer(self.version(of: bundle), than: self.version(of: .main)) else { throw Problem("The download holds no newer Pulpo. Nothing was changed.") }
        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    private static func get(_ address: String) async throws -> Data {
        guard let url = URL(string: address) else { throw Problem("The release has an unusable name.") }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            throw Problem(status == 404 ? "No public release was found." : "GitHub answered with error \(status). Try again later.")
        }
        return data
    }

    private static func version(of bundle: Bundle) -> String { bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    static func isNewer(_ version: String, than other: String) -> Bool { version.compare(other, options: .numeric) == .orderedDescending }

    static func isGenuine(_ data: Data, _ signature: Data, _ key: String) -> Bool {
        guard let raw = Data(base64Encoded: key), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
        return key.isValidSignature(signature, for: data)
    }

    /// For release.sh: writes the signature next to the file. The private key comes from standard input.
    static func sign(_ path: String) throws {
        guard let raw = Data(base64Encoded: readLine() ?? "") else { throw Problem("The key is missing.") }
        let data = try Data(contentsOf: URL(fileURLWithPath: path)), signature = try Curve25519.Signing.PrivateKey(rawRepresentation: raw).signature(for: data)
        guard isGenuine(data, signature, publicKey) else { throw Problem("This key does not belong to the app.") }
        try signature.write(to: URL(fileURLWithPath: path + ".sig"))
    }
}
