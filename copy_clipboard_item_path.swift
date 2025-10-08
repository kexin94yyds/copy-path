#!/usr/bin/env swift
import AppKit
import Foundation

struct CLIOptions {
    var style: OutputStyle = .plain
    var screenshotDirectory: URL? = nil
    var saveDirectory: URL? = nil
}

enum OutputStyle: String {
    case plain
    case shell
    case uri
}

let imageExtensions: Set<String> = [
    "png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "bmp", "pdf"
]

func printUsage() {
    let usage = """
    Usage: copy_clipboard_item_path.swift [options] [screenshot-directory]

    Options:
      --style plain|shell|uri    Format for copied path (default: plain)
      --save-dir PATH            Directory to stash clipboard images (default: ~/Pictures/ClipboardShots)
      -h, --help                 Show this help text

    If a screenshot directory is supplied positionally, it overrides the location
    discovered from com.apple.screencapture.
    """
    print(usage)
}

func expandPath(_ path: String) -> URL {
    let expanded = (path as NSString).expandingTildeInPath
    return URL(fileURLWithPath: expanded)
}

func parseOptions() -> CLIOptions {
    var options = CLIOptions()
    var args = CommandLine.arguments.dropFirst()

    func consumeValue(_ iterator: inout ArraySlice<String>) -> String? {
        guard let value = iterator.popFirst() else { return nil }
        return value
    }

    var positionalDirectory: URL? = nil
    while let arg = args.popFirst() {
        switch arg {
        case "--style":
            guard let value = consumeValue(&args), let parsed = OutputStyle(rawValue: value) else {
                fputs("Missing or invalid value for --style\n", stderr)
                exit(1)
            }
            options.style = parsed
        case "--save-dir":
            guard let value = consumeValue(&args) else {
                fputs("Missing value for --save-dir\n", stderr)
                exit(1)
            }
            options.saveDirectory = expandPath(value)
        case "-h", "--help":
            printUsage()
            exit(0)
        default:
            if arg.hasPrefix("-") {
                fputs("Unknown option: \(arg)\n", stderr)
                exit(1)
            }
            if positionalDirectory != nil {
                fputs("Only one positional directory argument is allowed\n", stderr)
                exit(1)
            }
            positionalDirectory = expandPath(arg)
        }
    }

    options.screenshotDirectory = positionalDirectory
    return options
}

func shellQuote(_ path: String) -> String {
    guard !path.isEmpty else { return "''" }
    var result = "'"
    for character in path {
        if character == "'" {
            result += "'\\''"
        } else {
            result.append(character)
        }
    }
    result.append("'")
    return result
}

func defaultScreenshotDirectory() -> URL? {
    if let defaults = UserDefaults(suiteName: "com.apple.screencapture"),
       let location = defaults.string(forKey: "location"),
       !location.isEmpty {
        return expandPath(location)
    }

    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    let fallbacks = [home.appendingPathComponent("Desktop"),
                     home.appendingPathComponent("Pictures").appendingPathComponent("Screenshots")]
    for candidate in fallbacks where fm.fileExists(atPath: candidate.path) {
        return candidate
    }
    return nil
}

func listFiles(in directory: URL) -> [URL] {
    let fm = FileManager.default
    guard let contents = try? fm.contentsOfDirectory(at: directory,
                                                     includingPropertiesForKeys: [.contentModificationDateKey],
                                                     options: [.skipsHiddenFiles]) else {
        return []
    }
    return contents.filter { url in
        var isDirectory: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }
}

func latestFile(in directory: URL) -> URL? {
    let candidates = listFiles(in: directory)
    guard !candidates.isEmpty else { return nil }
    return candidates.max { lhs, rhs in
        let lhsDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
        let rhsDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
        return lhsDate < rhsDate
    }
}

enum ClipboardExtractionResult {
    case file(url: URL)
    case image(data: Data)
    case none
}

func sanitizePathCandidate(_ string: String) -> [String] {
    let newlineSeparated = string
        .components(separatedBy: CharacterSet.whitespacesAndNewlines)
        .filter { !$0.isEmpty }
    var results: [String] = []

    for segment in newlineSeparated {
        let trimmedQuotes = segment.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        if trimmedQuotes.isEmpty { continue }
        results.append(trimmedQuotes)

        // Handle basic shell escaping of spaces.
        let unescapedSpaces = trimmedQuotes.replacingOccurrences(of: "\\ ", with: " ")
        if unescapedSpaces != trimmedQuotes {
            results.append(unescapedSpaces)
        }

        // Expand tilde paths
        let expandedTilde = (trimmedQuotes as NSString).expandingTildeInPath
        if expandedTilde != trimmedQuotes {
            results.append(expandedTilde)
        }
    }

    return Array(Set(results))
}

func inferFileURL(from string: String) -> URL? {
    let fm = FileManager.default

    // Try the whole string first in case of single-line copied path.
    let primaryCandidates = sanitizePathCandidate(string)

    for candidate in primaryCandidates {
        if candidate.lowercased().hasPrefix("file://"), let url = URL(string: candidate), url.isFileURL {
            return url
        }
        let decoded = candidate.removingPercentEncoding ?? candidate
        if fm.fileExists(atPath: decoded) {
            return URL(fileURLWithPath: decoded)
        }
    }

    return nil
}

func extractClipboardItem() -> ClipboardExtractionResult {
    let pasteboard = NSPasteboard.general
    guard let items = pasteboard.pasteboardItems, !items.isEmpty else {
        return .none
    }

    for item in items {
        if let fileURLString = item.string(forType: .fileURL),
           let url = URL(string: fileURLString), url.isFileURL {
            return .file(url: url)
        }
        if let plainString = item.string(forType: .string),
           let inferred = inferFileURL(from: plainString) {
            return .file(url: inferred)
        }
        if let pngData = item.data(forType: .png) {
            return .image(data: pngData)
        }
        if let tiffData = item.data(forType: .tiff),
           let imageRep = NSBitmapImageRep(data: tiffData),
           let pngData = imageRep.representation(using: .png, properties: [:]) {
            return .image(data: pngData)
        }
    }

    return .none
}

func ensureDirectory(_ directory: URL) throws {
    var isDirectory: ObjCBool = false
    let fm = FileManager.default
    if fm.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
        if !isDirectory.boolValue {
            throw NSError(domain: "copy_clipboard_item_path", code: 1, userInfo: [NSLocalizedDescriptionKey: "Save path exists but is not a directory: \(directory.path)"])
        }
        return
    }
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
}

func generateFilename(baseDir: URL) -> URL {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyyMMdd_HHmmss"
    let baseName = "Clipboard_" + formatter.string(from: Date())
    var candidate = baseDir.appendingPathComponent(baseName).appendingPathExtension("png")
    let fm = FileManager.default
    var suffix = 1
    while fm.fileExists(atPath: candidate.path) {
        suffix += 1
        candidate = baseDir.appendingPathComponent("\(baseName)_\(suffix)").appendingPathExtension("png")
    }
    return candidate
}

func saveImage(_ data: Data, to directory: URL) throws -> URL {
    try ensureDirectory(directory)
    let destination = generateFilename(baseDir: directory)
    try data.write(to: destination, options: .atomic)
    return destination
}

func copyStringToClipboard(_ value: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(value, forType: .string)
}

func isImageFile(_ url: URL) -> Bool {
    return imageExtensions.contains(url.pathExtension.lowercased())
}

func copyMixedToClipboard(fileURL url: URL, style: OutputStyle) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()

    var writings: [NSPasteboardWriting] = []
    if isImageFile(url), let img = NSImage(contentsOf: url) {
        writings.append(img) // image/tiff
    }
    writings.append(url as NSURL) // public.file-url
    _ = pasteboard.writeObjects(writings)

    // Also provide a plain-text representation for Terminal/pbpaste users
    let text: String
    switch style {
    case .plain:
        text = url.path
    case .shell:
        text = shellQuote(url.path)
    case .uri:
        text = url.absoluteString
    }
    pasteboard.setString(text, forType: .string)
    // Compatibility for older apps (optional)
    pasteboard.setPropertyList([url.path], forType: NSPasteboard.PasteboardType("NSFilenamesPboardType"))
}

func main() {
    let options = parseOptions()
    let extraction = extractClipboardItem()
    let fm = FileManager.default
    let saveDir = options.saveDirectory ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Pictures").appendingPathComponent("ClipboardShots")

    var targetURL: URL? = nil

    switch extraction {
    case .file(let url):
        targetURL = url
    case .image(let data):
        do {
            targetURL = try saveImage(data, to: saveDir)
        } catch {
            fputs("Failed to save clipboard image: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    case .none:
        break
    }

    if targetURL == nil {
        let directory = options.screenshotDirectory ?? defaultScreenshotDirectory()
        if let dir = directory, let latest = latestFile(in: dir) {
            targetURL = latest
        }
    }

    guard let resolvedURL = targetURL else {
        fputs("No file, image, or screenshots available to copy.\n", stderr)
        exit(1)
    }

    let path: String
    switch options.style {
    case .plain:
        path = resolvedURL.path
    case .shell:
        path = shellQuote(resolvedURL.path)
    case .uri:
        path = resolvedURL.absoluteString
    }

    copyMixedToClipboard(fileURL: resolvedURL, style: options.style)
    print("Copied path to clipboard: \(path)")
}

main()
