import Darwin
import Foundation

/// A crash as `POST /v4/crashes` takes it: the exception's type and the crashed thread's frames,
/// never the exception's message or the termination reason, which the backend refuses.
nonisolated struct CrashReport: Codable, Equatable, Sendable {
    struct Frame: Codable, Equatable, Sendable {
        let image: String
        let offset: Int?
        let build_id: String?
        let in_app: Bool
    }

    let client_report_id: String
    var user_id: String?
    let source: String
    let platform: String
    let app_version: String
    let app_build: String?
    let os_version: String
    let model: String
    let exception_type: String
    let occurred_at: String
    let frames: [Frame]

    static let maxFrames = 64

    /// An image UUID as the backend takes it, 1 to 64 hex digits and dashes; another one would
    /// refuse the whole upload.
    static func buildId(_ uuid: String) -> String? {
        (1...64).contains(uuid.count) && uuid.allSatisfy({ $0.isASCII && ($0.isHexDigit || $0 == "-") }) ? uuid : nil
    }

    /// The crashed thread's frames, top first, from `MXCallStackTree.jsonRepresentation()`, whose
    /// root frame is the top one. The crashed thread's stack can come back empty
    /// (https://developer.apple.com/forums/thread/736548), and then another thread's stands in.
    static func frames(fromCallStackTree json: Data, appImage: String) -> [Frame] {
        struct Node: Decodable {
            let binaryName: String?
            let binaryUUID: String?
            let offsetIntoBinaryTextSegment: Int?
            let subFrames: [Node]?
        }
        struct Stack: Decodable {
            let threadAttributed: Bool?
            let callStackRootFrames: [Node]
        }
        struct Tree: Decodable {
            let callStacks: [Stack]
        }
        guard let tree = try? JSONDecoder().decode(Tree.self, from: json) else { return [] }
        let stacks = tree.callStacks.filter { !$0.callStackRootFrames.isEmpty }
        guard let stack = stacks.first(where: { $0.threadAttributed == true }) ?? stacks.first else { return [] }
        var frames: [Frame] = []
        var node = stack.callStackRootFrames.first
        while let current = node, frames.count < maxFrames {
            let image = line(current.binaryName ?? "", max: 128)
            frames.append(Frame(
                image: image.isEmpty ? "?" : image,
                offset: current.offsetIntoBinaryTextSegment.flatMap { $0 >= 0 ? $0 : nil },
                build_id: current.binaryUUID.flatMap(buildId),
                in_app: image == appImage
            ))
            node = current.subFrames?.first
        }
        return frames
    }

    /// The Objective-C exception's name when it reads as a type, else the Mach exception and
    /// signal, such as `EXC_BAD_ACCESS (SIGSEGV)`. Any code can name an exception, so a name with
    /// other characters may hold a message and is not sent.
    static func exceptionType(mach: Int?, signal: Int?, objectiveC name: String?) -> String {
        if let name, (1...96).contains(name.count),
           name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_.$".contains($0)) }) {
            return name
        }
        let machName = mach.map { machNames[$0] ?? "EXC_\($0)" }
        let signalName = signal.map { signalNames[$0] ?? "SIG\($0)" }
        switch (machName, signalName) {
        case let (mach?, signal?): return "\(mach) (\(signal))"
        case let (mach?, nil): return mach
        case let (nil, signal?): return signal
        case (nil, nil): return "unknown"
        }
    }

    private static let machNames: [Int: String] = [
        Int(EXC_BAD_ACCESS): "EXC_BAD_ACCESS", Int(EXC_BAD_INSTRUCTION): "EXC_BAD_INSTRUCTION",
        Int(EXC_ARITHMETIC): "EXC_ARITHMETIC", Int(EXC_EMULATION): "EXC_EMULATION",
        Int(EXC_SOFTWARE): "EXC_SOFTWARE", Int(EXC_BREAKPOINT): "EXC_BREAKPOINT",
        Int(EXC_SYSCALL): "EXC_SYSCALL", Int(EXC_MACH_SYSCALL): "EXC_MACH_SYSCALL",
        Int(EXC_RPC_ALERT): "EXC_RPC_ALERT", Int(EXC_CRASH): "EXC_CRASH",
        Int(EXC_RESOURCE): "EXC_RESOURCE", Int(EXC_GUARD): "EXC_GUARD",
        Int(EXC_CORPSE_NOTIFY): "EXC_CORPSE_NOTIFY",
    ]

    private static let signalNames: [Int: String] = [
        Int(SIGHUP): "SIGHUP", Int(SIGINT): "SIGINT", Int(SIGQUIT): "SIGQUIT", Int(SIGILL): "SIGILL",
        Int(SIGTRAP): "SIGTRAP", Int(SIGABRT): "SIGABRT", Int(SIGFPE): "SIGFPE", Int(SIGKILL): "SIGKILL",
        Int(SIGBUS): "SIGBUS", Int(SIGSEGV): "SIGSEGV", Int(SIGSYS): "SIGSYS", Int(SIGPIPE): "SIGPIPE",
        Int(SIGALRM): "SIGALRM", Int(SIGTERM): "SIGTERM",
    ]

    /// One line of at most `max` characters, as the backend stores text.
    static func line(_ text: String, max: Int) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }).prefix(max))
    }

    /// `app_version`'s and `app_build`'s characters at the backend; anything else is left out.
    static func versionField(_ text: String?, allowed: (Character) -> Bool) -> String? {
        guard let text, !text.isEmpty, text.count <= 32, text.allSatisfy(allowed) else { return nil }
        return text
    }

    /// The account in a backend access token (`sub`), which the backend keeps only when it is the
    /// uploading session's.
    static func userId(fromAccessToken token: String?) -> String? {
        let parts = token?.split(separator: ".") ?? []
        guard parts.count == 3, let payload = Data(base64URL: String(parts[1])),
              let claims = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let sub = claims["sub"] as? String, UUID(uuidString: sub) != nil else { return nil }
        return sub
    }
}
