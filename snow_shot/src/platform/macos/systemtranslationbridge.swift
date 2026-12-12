import Foundation
import Translation

@_cdecl("snow_macos_system_translation_available")
public func snowMacosSystemTranslationAvailable() -> Bool {
    if #available(macOS 15.0, *) {
        return true
    }
    return false
}

public typealias SnowSystemTranslationCompletion = @convention(c) (
    UInt64,
    UnsafePointer<CChar>?,
    UnsafePointer<CChar>?
) -> Void

private final class TranslationTaskRegistry: @unchecked Sendable {
    static let shared = TranslationTaskRegistry()
    private let lock = NSLock()
    private var nextToken: UInt64 = 1
    private var tasks: [UInt64: Task<Void, Never>] = [:]

    func allocateToken() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        let token = nextToken
        nextToken &+= 1
        if nextToken == 0 {
            nextToken = 1
        }
        return token
    }

    func store(token: UInt64, task: Task<Void, Never>) {
        lock.lock()
        tasks[token] = task
        lock.unlock()
    }

    func finish(token: UInt64) {
        lock.lock()
        tasks.removeValue(forKey: token)
        lock.unlock()
    }

    func cancel(token: UInt64) {
        lock.lock()
        let task = tasks.removeValue(forKey: token)
        lock.unlock()
        task?.cancel()
    }
}

private func mapSnowShotLanguageIdentifier(_ code: String) -> String {
    switch code {
    case "zh-Hans":
        return "zh-Hans-CN"
    case "zh-Hant":
        return "zh-Hant-TW"
    case "en":
        return "en-US"
    case "ar":
        return "ar-AE"
    case "pt":
        return "pt-BR"
    default:
        return code
    }
}

private func invokeCompletion(
    _ completion: SnowSystemTranslationCompletion,
    token: UInt64,
    translated: String?,
    error: String?
) {
    if let translated {
        translated.withCString { cTranslated in
            completion(token, cTranslated, nil)
        }
    } else if let error {
        error.withCString { cError in
            completion(token, nil, cError)
        }
    } else {
        "".withCString { empty in
            completion(token, nil, empty)
        }
    }
}

@_cdecl("snow_macos_system_translate")
public func snowMacosSystemTranslate(
    _ textPtr: UnsafePointer<CChar>,
    _ sourcePtr: UnsafePointer<CChar>,
    _ targetPtr: UnsafePointer<CChar>,
    _ completion: SnowSystemTranslationCompletion
) -> UInt64 {
    guard #available(macOS 15.0, *) else {
        invokeCompletion(completion, token: 0, translated: nil, error: "UNAVAILABLE")
        return 0
    }

    let text = String(cString: textPtr)
    let sourceCode = mapSnowShotLanguageIdentifier(String(cString: sourcePtr))
    let targetCode = mapSnowShotLanguageIdentifier(String(cString: targetPtr))
    let token = TranslationTaskRegistry.shared.allocateToken()

    let task = Task {
        defer {
            TranslationTaskRegistry.shared.finish(token: token)
        }
        if Task.isCancelled {
            return
        }

        let sourceLang = Locale.Language(identifier: sourceCode)
        let targetLang = Locale.Language(identifier: targetCode)
        let availability = LanguageAvailability()
        let status = await availability.status(from: sourceLang, to: targetLang)

        if Task.isCancelled {
            return
        }

        switch status {
        case .installed:
            do {
                let session = TranslationSession(installedSource: sourceLang, target: targetLang)
                let response = try await session.translate(text)
                if Task.isCancelled {
                    return
                }
                invokeCompletion(completion, token: token, translated: response.targetText, error: nil)
            } catch is CancellationError {
                return
            } catch {
                invokeCompletion(
                    completion,
                    token: token,
                    translated: nil,
                    error: "TRANSLATION_FAILED:\(error.localizedDescription)"
                )
            }
        case .supported:
            invokeCompletion(
                completion,
                token: token,
                translated: nil,
                error: "LANGUAGE_PACK_NOT_INSTALLED:\(sourceCode)->\(targetCode)"
            )
        case .unsupported:
            invokeCompletion(
                completion,
                token: token,
                translated: nil,
                error: "UNSUPPORTED_LANGUAGE_PAIR:\(sourceCode)->\(targetCode)"
            )
        @unknown default:
            invokeCompletion(
                completion,
                token: token,
                translated: nil,
                error: "UNSUPPORTED_LANGUAGE_PAIR:\(sourceCode)->\(targetCode)"
            )
        }
    }

    TranslationTaskRegistry.shared.store(token: token, task: task)
    return token
}

@_cdecl("snow_macos_system_translation_cancel")
public func snowMacosSystemTranslationCancel(_ token: UInt64) {
    TranslationTaskRegistry.shared.cancel(token: token)
}
