import AppKit
import UniformTypeIdentifiers

@MainActor
enum FileDialogs {
    static func openFiles(title: String = "选择媒体文件", allowsMultiple: Bool = true) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = "选择要处理的视频、音频或字幕文件"
        panel.prompt = "添加"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = allowsMultiple
        panel.canCreateDirectories = false
        panel.resolvesAliases = true
        panel.showsHiddenFiles = false
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func openFile(title: String, message: String, allowedExtensions: [String]? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = "选择"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let allowedExtensions {
            panel.allowedContentTypes = allowedExtensions.compactMap { UTType(filenameExtension: $0) }
        }
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func openDirectory(title: String = "选择文件夹", message: String = "") -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func saveFile(title: String, defaultName: String, allowedTypes: [UTType] = []) -> URL? {
        let panel = NSSavePanel()
        panel.title = title
        panel.nameFieldStringValue = defaultName
        panel.canCreateDirectories = true
        if !allowedTypes.isEmpty {
            panel.allowedContentTypes = allowedTypes
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
