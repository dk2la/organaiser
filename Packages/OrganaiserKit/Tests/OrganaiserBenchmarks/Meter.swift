import Darwin
import Foundation

/// What a piece of work took of this process.
struct Cost {
    var milliseconds: Double
    var cpuMilliseconds: Double
    var writtenBytes: UInt64
}

/// Measures work and prints one line for it, which `./run.sh bench` collects.
enum Meter {
    /// The typical cost of `work` over `runs` runs, after one that only warms up.
    @discardableResult
    static func measure(
        _ name: String, runs: Int = 7, isolation: isolated (any Actor)? = #isolation,
        _ work: () async throws -> Void
    ) async rethrows -> Cost {
        try await work()
        var costs: [Cost] = []
        for _ in 0..<runs {
            let (start, cpu, written) = (ContinuousClock.now, cpuTime, writtenBytes)
            try await work()
            let time = ContinuousClock.now - start
            costs.append(Cost(
                milliseconds: time / .milliseconds(1), cpuMilliseconds: cpuTime - cpu,
                writtenBytes: writtenBytes - written))
        }
        let cost = Cost(
            milliseconds: median(costs.map(\.milliseconds)), cpuMilliseconds: median(costs.map(\.cpuMilliseconds)),
            writtenBytes: median(costs.map(\.writtenBytes)))
        report(name, cost)
        return cost
    }

    static func report(_ name: String, _ cost: Cost) {
        print("bench\t\(name)\t\(String(format: "%.2f", cost.milliseconds)) ms\t"
            + "\(String(format: "%.2f", cost.cpuMilliseconds)) ms CPU\t\(cost.writtenBytes / 1024) KB written")
    }

    static func report(_ name: String, _ value: String) { print("bench\t\(name)\t\(value)") }

    private static func median<Value: Comparable>(_ values: [Value]) -> Value { values.sorted()[values.count / 2] }

    /// What all threads computed so far, in milliseconds.
    static var cpuTime: Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1_000_000 }

    /// What the process asked the file system to write so far.
    private static var writtenBytes: UInt64 { usage.ri_logical_writes }

    /// The memory the system counts for this process, in megabytes, as Activity Monitor shows it.
    static var footprint: Double { Double(usage.ri_phys_footprint) / 1_048_576 }

    private static var usage: rusage_info_v4 {
        var usage = rusage_info_v4()
        withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                _ = proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return usage
    }
}
