/// Median and fastest wall time of repeated runs, after one unmeasured run.
struct Measurement {
    let name: String
    let median: Duration
    let fastest: Duration

    init(
        _ name: String,
        runs: Int = 21,
        _ body: () -> Int
    ) {
        let clock = ContinuousClock()
        let expected = body()
        var times: [Duration] = []

        for _ in 0..<runs {
            var result = 0
            times.append(
                clock.measure {
                    result = body()
                }
            )
            // Uses the result, and catches a variant that does different work per run.
            precondition(result == expected, "\(name) is not deterministic")
        }

        times.sort()
        self.name = name
        self.median = times[times.count / 2]
        self.fastest = times[0]
    }
}

func report(
    _ title: String,
    _ measurements: [Measurement]
) {
    print("\n\(title)")

    for item in measurements {
        let ratio = measurements[0].median / item.median
        print(
            "  " + padded(item.name, 44)
                + padded(milliseconds(item.median), 12)
                + padded(milliseconds(item.fastest), 12)
                + "\(Double(Int(ratio * 100)) / 100)x"
        )
    }
}

private func milliseconds(
    _ duration: Duration
) -> String {
    let value = duration / .microseconds(1)
    return "\(Double(Int(value)) / 1000) ms"
}

private func padded(
    _ text: String,
    _ width: Int
) -> String {
    text + String(repeating: " ", count: max(1, width - text.count))
}
