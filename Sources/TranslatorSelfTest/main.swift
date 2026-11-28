import Foundation
import TranslatorCore

var failures = 0
var passed = 0

func expect(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if condition {
        passed += 1
    } else {
        failures += 1
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
    }
}

// 1. DoubleCopyDetector: triggers on two quick Cmd+C presses
do {
    let detector = DoubleCopyDetector(threshold: 0.4)
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 10.0), "First Cmd+C should not trigger")
    expect(detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 10.25), "Second Cmd+C within threshold should trigger")
}

// 2. DoubleCopyDetector: does not trigger when interval exceeds threshold
do {
    let detector = DoubleCopyDetector(threshold: 0.4)
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 10.0), "First press should not trigger")
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 10.5), "Delayed second press should not trigger")
}

// 3. DoubleCopyDetector: resets after triggering so 3rd press does not re-trigger
do {
    let detector = DoubleCopyDetector(threshold: 0.4)
    _ = detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 1.0)
    expect(detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 1.2), "Second press should trigger")
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 1.35), "Third press immediately after should not re-trigger")
}

// 4. DoubleCopyDetector: ignores key repeat
do {
    let detector = DoubleCopyDetector(threshold: 0.4)
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 1.0), "Initial press should not trigger")
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: true, timestamp: 1.1), "Repeated key should not trigger")
}

// 5. DoubleCopyDetector: resets on different key or extra modifiers
do {
    let detector = DoubleCopyDetector(threshold: 0.4)
    _ = detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 1.0)
    expect(!detector.handleKeyDown(keyCode: 9, isCommandOnly: true, isRepeat: false, timestamp: 1.1), "Different key should not trigger")
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: true, isRepeat: false, timestamp: 1.2), "Cmd+C after another key should restart sequence")
    expect(!detector.handleKeyDown(keyCode: DoubleCopyDetector.cKeyCode, isCommandOnly: false, isRepeat: false, timestamp: 1.3), "Cmd+Shift+C should not trigger")
}

// 6. GoogleTranslateService: parse single sentence
do {
    let json = #"[[["Привет, мир!","Hello, world!",null,null,10]],null,"en"]"#
    let result = try GoogleTranslateService.parseResponse(Data(json.utf8))
    expect(result == "Привет, мир!", "Expected 'Привет, мир!', got '\(result)'")
} catch {
    expect(false, "Unexpected error parsing single sentence: \(error)")
}

// 7. GoogleTranslateService: parse multi-sentence response
do {
    let json = #"[[["Первая строка.\n","First line.\n",null,null,10],["Вторая строка.","Second line.",null,null,10]],null,"en"]"#
    let result = try GoogleTranslateService.parseResponse(Data(json.utf8))
    expect(result == "Первая строка.\nВторая строка.", "Expected multi-sentence join, got '\(result)'")
} catch {
    expect(false, "Unexpected error parsing multi-sentence: \(error)")
}

// 8. GoogleTranslateService: malformed JSON throws invalidResponse
do {
    _ = try GoogleTranslateService.parseResponse(Data(#"{"error": "bad"}"#.utf8))
    expect(false, "Expected invalidResponse error")
} catch let error as TranslationError {
    expect(error == .invalidResponse, "Expected .invalidResponse, got \(error)")
} catch {
    expect(false, "Unexpected error type: \(error)")
}

// 9. GoogleTranslateService: URL building
do {
    let url = GoogleTranslateService.buildURL(for: "Hello world", targetLanguage: "ru")
    expect(url != nil, "URL should not be nil")
    if let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        expect(items["client"] == "gtx", "client=gtx")
        expect(items["sl"] == "auto", "sl=auto")
        expect(items["tl"] == "ru", "tl=ru")
        expect(items["dt"] == "t", "dt=t")
        expect(items["q"] == "Hello world", "q=Hello world")
    }
}

// 10. GoogleTranslateService: clients5 fallback parsing & URL building
do {
    let jsonNested = #"[["Привет, мир","en"]]"#
    let result1 = try GoogleTranslateService.parseClients5Response(Data(jsonNested.utf8))
    expect(result1 == "Привет, мир", "clients5 nested format")

    let jsonFlat = #"["Привет, мир"]"#
    let result2 = try GoogleTranslateService.parseClients5Response(Data(jsonFlat.utf8))
    expect(result2 == "Привет, мир", "clients5 flat format")

    let url = GoogleTranslateService.buildClients5URL(for: "Hello", targetLanguage: "ru")
    expect(url?.host == "clients5.google.com", "clients5 host")
} catch {
    expect(false, "Unexpected error in clients5 tests: \(error)")
}

print("Self-tests completed: \(passed) passed, \(failures) failed.")
exit(failures == 0 ? 0 : 1)
