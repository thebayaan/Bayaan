// @ai-generated
import XCTest

/// Repeats one action many times and asks `scripts/walk-ios.sh` to measure the app from the Mac, where the
/// app of a simulator is an ordinary process: its footprint, threads and open files, the live objects of
/// each class, and at the end the objects that nothing refers to any more.
///
/// The raw reports are kept beside the screenshots as `memory-*.txt`.
@MainActor
class AppWalkMemoryCase: AppWalkReadingCase {
    private struct Sample {
        let process: Int
        let megabytes: Int
        let threads: Int
        let files: Int
        /// Live objects of the app's own classes, by name.
        let objects: [String: Int]
    }

    /// Runs `action` `warmUp` times and then `each` times between two measurements, `rounds` times over.
    ///
    /// - Parameter limit: how many MB the app may gain after the warm-up.
    func repeatAndMeasure(
        _ name: String, warmUp: Int, each: Int, rounds: Int = 4, limit: Int = 60, _ action: (Int) -> Void
    ) {
        // The most that walk-ios.sh gives: the start of the flow counts too, and a busy Mac measures slowly.
        executionTimeAllowance = 900
        let start = Date()
        var done = 0
        func act(_ times: Int) {
            for _ in 0..<times {
                autoreleasepool { action(done) }
                done += 1
            }
        }
        act(warmUp)
        guard let first = sample("\(name)-0", objects: true) else { return }
        var samples = [first]
        let measuredFrom = done
        for round in 1...rounds {
            act(each)
            // What is left has to do for the search for leaks. The list of objects takes the longest.
            let isLast = round == rounds || Date().timeIntervalSince(start) > 360
            guard let next = sample("\(name)-\(round)", objects: isLast) else { return }
            samples.append(next)
            if isLast { break }
        }
        let last = samples[samples.count - 1]
        require(last.process == first.process, "\(name): the same app until the end, not one that was started anew")
        let repetitions = done - measuredFrom

        let kept = last.objects.compactMap { type, count -> (type: String, gain: Int)? in
            let gain = count - (first.objects[type] ?? 0)
            return gain * 2 >= repetitions ? (type, gain) : nil
        }.sorted { ($1.gain, $0.type) < ($0.gain, $1.type) }
        let leaked = leaks(name)

        let footprints = samples.map { String($0.megabytes) }.joined(separator: " ")
        print("memory: \(name): \(footprints) MB, \(last.threads) threads (\(first.threads) at first), "
            + "\(last.files) files (\(first.files)), \(leaked.summary), \(repetitions) repetitions")
        if !kept.isEmpty {
            print("memory: \(name) keeps " + kept.prefix(20).map { "\($0.type) +\($0.gain)" }.joined(separator: ", "))
        }
        shot("after-\(done)")

        let gain = last.megabytes - first.megabytes
        note(gain <= limit, "\(name): \(gain) MB more after \(repetitions) repetitions: \(footprints)")
        note(last.threads - first.threads < 40, "\(name): threads rose from \(first.threads) to \(last.threads)")
        note(last.files - first.files < 40, "\(name): open files rose from \(first.files) to \(last.files)")
        note(leaked.own.isEmpty, "\(name): leaked \(leaked.own.joined(separator: ", "))")
        let screens = kept.filter { $0.type.range(of: "(Model|Store|Controller|Coordinator|Player)$", options: .regularExpression) != nil }
        note(screens.isEmpty, "\(name): kept " + screens.map { "\($0.type) +\($0.gain)" }.joined(separator: ", "))
    }

    // MARK: - Answers of the script

    private func sample(_ name: String, objects listsObjects: Bool) -> Sample? {
        waitUntil(3) { false }
        let answer = scriptAnswer("\(listsObjects ? "measure" : "footprint")-\(name)", timeout: 200) ?? ""
        var numbers: [String: Int] = [:]
        var objects: [String: Int] = [:]
        for line in answer.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
            if parts.count == 2 { numbers[parts[0]] = Int(parts[1]) }
            if parts.count == 3, parts[0] == "object", let count = Int(parts[1]) { objects[parts[2], default: 0] += count }
        }
        guard let megabytes = numbers["footprint"], megabytes > 0 else {
            require(false, "the footprint of the app from walk-ios.sh, not '\(answer.prefix(200))'")
            return nil
        }
        if listsObjects, objects.isEmpty { print("memory: \(name): no list of live objects") }
        return Sample(process: numbers["process"] ?? 0, megabytes: megabytes, threads: numbers["threads"] ?? 0, files: numbers["files"] ?? 0, objects: objects)
    }

    private func leaks(_ name: String) -> (summary: String, own: [String]) {
        let report = scriptAnswer("leaks-\(name)", timeout: 200) ?? ""
        // "Process 4711: 12 leaks for 1024 total leaked bytes."
        guard let count = report.range(of: "[0-9]+ leaks? for", options: .regularExpression) else {
            return ("leaks not measured", [])
        }
        var own: Set<String> = []
        for line in report[count.upperBound...].split(separator: "\n") {
            // "   1 (48 bytes) ROOT CYCLE: <BayaanUI.SomeModel 0x600000c0> [48]"
            if let type = line.range(of: "(?<=<)[^<>]*Bayaan[A-Za-z]*\\.[^ >]+", options: .regularExpression) {
                own.insert(String(line[type]))
            }
        }
        return ("\(report[count].split(separator: " ")[0]) leaks", own.sorted())
    }
}
