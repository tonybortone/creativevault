// creativevault-host: the Chrome native messaging host com.designcheer.creativevault.
//
// Chrome starts it and talks over standard input and output with length prefixed JSON.
// Usage outside Chrome:
//   creativevault-host --install [<extension-id> …]          write the host manifest, for these ids or,
//                                                             with none, the ids the app lets in
//   creativevault-host --print-manifest [<extension-id> …]   print it instead
//   creativevault-host --version
import CreativeVaultCore
import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func executableURL() -> URL {
    let path = CommandLine.arguments[0]
    let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(path)
    return url.resolvingSymlinksInPath().standardizedFileURL
}

/// With no ids, the ones the app itself lets in (HostInstaller.extensionIDs).
func manifest(for given: [String]) -> HostManifest {
    let ids = given.isEmpty ? HostInstaller.extensionIDs : given
    for id in ids where !HostManifest.isValidExtensionID(id) {
        fail("\(id) is not a Chrome extension id (32 letters from a to p).")
    }
    return HostManifest(executable: executableURL(), extensionIDs: ids)
}

switch arguments.first {
case "--version":
    // The host sits in CreativeVault.app/Contents/MacOS, so its main bundle is the app and
    // AppVersion reads the app's Info.plist. scripts/check-distribution.sh reads this line.
    print("creativevault-host, protocol \(NativeHost.protocolVersion), version \(AppVersion.current)")
    exit(0)
case "--install":
    do {
        let written = try manifest(for: Array(arguments.dropFirst())).install(home: HostInstaller.home)
        for url in written { print("Wrote \(url.path)") }
        exit(0)
    } catch let failed as HostManifest.WriteError {
        for url in failed.written { print("Wrote \(url.path)") }
        fail(failed.failures.map { "Could not write the manifest for \($0.browser.name): \($0.reason)" }.joined(separator: "\n"))
    } catch {
        fail("Could not write the manifest: \(error.localizedDescription)")
    }
case "--print-manifest":
    let data = (try? JSONFiles.encoder().encode(manifest(for: Array(arguments.dropFirst()))) ) ?? Data()
    print(String(decoding: data, as: UTF8.self))
    exit(0)
default:
    break
}

// Chrome passes the calling extension's origin as the first argument.
let origin = arguments.first { $0.hasPrefix("chrome-extension://") }
let host = NativeHost(environment: .live(origin: origin))
let reader = MessageReader(handle: .standardInput)
let writer = MessageWriter(handle: .standardOutput)

while true {
    do {
        guard let message = try reader.next() else { break }
        try writer.write(host.handle(message))
    } catch MessageFramingError.tooBig(let length) {
        try? writer.write(NativeHost.error(.tooBig, "The message is \(length / 1_000_000) MB. Chrome allows \(MessageFraming.maxIncomingBytes / 1_048_576) MiB."))
        do { try reader.discard(length) } catch { break }
    } catch {
        FileHandle.standardError.write(Data("creativevault-host: \(error)\n".utf8))
        break
    }
}
