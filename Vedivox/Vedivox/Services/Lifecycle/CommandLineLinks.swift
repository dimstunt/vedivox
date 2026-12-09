import Foundation

/// Keeps `~/.local/bin` pointing at the commands inside the running app.
///
/// The `vedivox` and `vedivox-mcp` binaries ship in `Vedivox.app/Contents/Helpers`,
/// so an app update (Sparkle's included) brings new commands only through links.
/// Installs before that copied the binaries; a link may also point into another
/// copy of the app. Both are put right at launch. A missing name is not created,
/// and a link elsewhere (a development build) or a file of another program under
/// one of these names is left alone.
enum CommandLineLinks {
    enum Entry: Equatable {
        case missing
        case link(String)
        /// A regular file; `isVedivox` when it carries the app's link scheme, as
        /// every build of both commands does, the ones from before the rename too.
        case file(isVedivox: Bool)
    }

    /// The name in the bin folder and what it should link to.
    struct Spec: Equatable {
        let name: String
        let target: String
        /// The command the name stands for: a link into any Vedivox.app at it is ours.
        let command: String
    }

    /// Any build of the commands contains this (`vedivox://meeting/…`, `vox://meeting/…`).
    static let marker = Data("vox://meeting/".utf8) // rename:keep

    static func specs(helpers: URL) -> [Spec] {
        ["vedivox", "vedivox-mcp"].map { Spec(name: $0, target: helpers.appendingPathComponent($0).path, command: $0) }
            // The names before the rename link to the new ones, as cli_alias.sh makes them.
            + [Spec(name: "vox", target: "vedivox", command: "vedivox"), // rename:keep
               Spec(name: "vox-mcp", target: "vedivox-mcp", command: "vedivox-mcp")] // rename:keep
    }

    static func shouldReplace(_ entry: Entry, with spec: Spec) -> Bool {
        switch entry {
        case .missing: false
        case .link(let destination): destination != spec.target && destination.hasSuffix("/Vedivox.app/Contents/Helpers/\(spec.command)")
        case .file(let isVedivox): isVedivox
        }
    }

    static func entry(at path: String, fileManager: FileManager = .default) -> Entry {
        if let destination = try? fileManager.destinationOfSymbolicLink(atPath: path) { return .link(destination) }
        guard fileManager.fileExists(atPath: path) else { return .missing }
        let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped)
        return .file(isVedivox: data?.range(of: marker) != nil)
    }

    /// Replaces what `shouldReplace` says; returns the names it relinked.
    @discardableResult
    static func repair(binDirectory: URL, helpers: URL, fileManager: FileManager = .default) -> [String] {
        specs(helpers: helpers).compactMap { spec in
            let path = binDirectory.appendingPathComponent(spec.name).path
            guard shouldReplace(entry(at: path, fileManager: fileManager), with: spec) else { return nil }
            do {
                try fileManager.removeItem(atPath: path)
                try fileManager.createSymbolicLink(atPath: path, withDestinationPath: spec.target)
                return spec.name
            } catch {
                Log.error("CommandLineLinks: cannot relink \(path): \(error.localizedDescription)")
                return nil
            }
        }
    }

    /// Only an app installed in an Applications folder, with the commands inside:
    /// a build run from its build folder must not take the links over.
    static func repairAtLaunch(bundle: URL = Bundle.main.bundleURL) {
        let helpers = bundle.appendingPathComponent("Contents/Helpers")
        guard bundle.deletingLastPathComponent().lastPathComponent == "Applications",
              FileManager.default.isExecutableFile(atPath: helpers.appendingPathComponent("vedivox").path)
        else { return }
        let bin = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin")
        for name in repair(binDirectory: bin, helpers: helpers) {
            Log.info("CommandLineLinks: \(bin.path)/\(name) now links to the app's command")
        }
    }
}
