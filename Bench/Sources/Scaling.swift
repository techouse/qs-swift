import Foundation
import QsSwift

// Scaling matrix for decode/encode workloads that used to grow quadratically (qs 6.17.2 sync).
//
//   .build/release/QsSwiftBench scaling
//   SIZES=250,1000,4000 RUNS=5 ONLY=indexed .build/release/QsSwiftBench scaling
//
// Each workload runs once to warm up, then `RUNS` times per size (default 3); the table shows
// the median and the ratio to the size a quarter as large (≈4 when linear, ≈16 when
// quadratic). A workload stops growing once a median passes `BUDGET_MS` (default 4000).

struct ScalingWorkload {
  let name: String
  let run: (Int) throws -> Void
}

private func query(_ count: Int, _ part: (Int) -> String) -> String {
  (0..<count).map(part).joined(separator: "&")
}

private func unlimited(listLimit: Int = .max) -> DecodeOptions {
  DecodeOptions(listLimit: listLimit, parameterLimit: .max)
}

private func decodeWorkload(
  _ name: String,
  options: @escaping (Int) -> DecodeOptions = { _ in unlimited() },
  part: @escaping (Int) -> String
) -> ScalingWorkload {
  ScalingWorkload(name: name) { size in
    let input = query(size, part)
    _ = try Qs.decode(input, options: options(size))
  }
}

let scalingWorkloads: [ScalingWorkload] = [
  decodeWorkload("duplicates a=1&a=2…") { "a=\($0)" },
  decodeWorkload("push a[]=…") { "a[]=\($0)" },
  decodeWorkload("folded hot pair a=/a[]=…") { $0 % 2 == 0 ? "a=\($0)" : "a[]=\($0)" },
  ScalingWorkload(name: "folded many pairs k0…kn + k0[]…kn[]") { size in
    let half = size / 2
    let input =
      (0..<half).map { "k\($0)=\($0)" }
      + (0..<half).map { "k\($0)[]=\($0 + half)" }
    _ = try Qs.decode(input.joined(separator: "&"), options: unlimited())
  },
  decodeWorkload("indexed a[0]…a[n]") { "a[\($0)]=\($0)" },
  ScalingWorkload(name: "reversed a[n]…a[0]") { size in
    _ = try Qs.decode(query(size) { "a[\(size - 1 - $0)]=\($0)" }, options: unlimited())
  },
  decodeWorkload("sparse a[3i]") { "a[\($0 * 3)]=\($0)" },
  ScalingWorkload(name: "nested a[i][j]") { size in
    _ = try Qs.decode(query(size) { "a[\($0 / 2)][\($0 % 2)]=\($0)" }, options: unlimited())
  },
  ScalingWorkload(name: "nested sparse, two writes each") { size in
    _ = try Qs.decode(query(size) { "a[\(($0 / 2) * 3)][\(($0 % 2) * 5)]=\($0)" }, options: unlimited())
  },
  decodeWorkload("list of maps a[i][k]") { "a[\($0 / 2)][k\($0 % 2)]=\($0)" },
  decodeWorkload("mixed scalar/container") { $0 % 2 == 0 ? "a[k\($0)]=\($0)" : "a=\($0)" },
  decodeWorkload("soft overflow a[]= (limit 20)", options: { _ in unlimited(listLimit: 20) }, part: { "a[]=\($0)" }),
  decodeWorkload(
    "duplicates past soft overflow (limit 20)",
    options: { _ in unlimited(listLimit: 20) },
    part: { "a=\($0)" }
  ),
  decodeWorkload("indices past listLimit 20", options: { _ in unlimited(listLimit: 20) }, part: { "a[\($0)]=\($0)" }),
  decodeWorkload(
    "strict limit, not hit (a[]=)",
    options: { size in DecodeOptions(listLimit: size, parameterLimit: .max, throwOnLimitExceeded: true) },
    part: { "a[]=\($0)" }
  ),
  decodeWorkload(
    "duplicates with comma enabled",
    options: { _ in DecodeOptions(listLimit: .max, comma: true, parameterLimit: .max) },
    part: { "a=\($0)" }
  ),
  ScalingWorkload(name: "comma a=1,2,…") { size in
    let input = "a=" + (0..<size).map(String.init).joined(separator: ",")
    _ = try Qs.decode(input, options: DecodeOptions(listLimit: .max, comma: true))
  },
  decodeWorkload("sparse maps a[101i][key]") { "a[\($0 * 101)][key]=\($0)" },
  ScalingWorkload(name: "strict limit, last push rejected") { size in
    let options = DecodeOptions(listLimit: size - 1, parameterLimit: .max, throwOnLimitExceeded: true)
    do {
      _ = try Qs.decode(query(size) { "a[]=\($0)" }, options: options)
      preconditionFailure("Expected the last push to exceed listLimit")
    } catch DecodeError.listLimitExceeded(let limit) where limit == size - 1 {
      return
    }
  },
  decodeWorkload(
    "typed decoder duplicates",
    options: { _ in
      DecodeOptions(
        decoder: { value, _, kind in
          if kind == .key { return value }
          return Int(value ?? "")
        },
        listLimit: .max,
        parameterLimit: .max
      )
    },
    part: { "a=\($0)" }
  ),
  ScalingWorkload(name: "object input a[i]") { size in
    var input: [String: Any] = [:]
    for index in 0..<size { input["a[\(index)]"] = "\(index)" }
    _ = try Qs.decode(input, options: unlimited())
  },
  ScalingWorkload(name: "object input a[] + a") { size in
    _ = try Qs.decode(["a": (0..<size).map(String.init), "a[]": "x"], options: unlimited())
  },
  ScalingWorkload(name: "encode a[i]") { size in
    _ = try Qs.encode(["a": (0..<size).map(String.init)])
  },
  ScalingWorkload(name: "encode comma") { size in
    _ = try Qs.encode(["a": (0..<size).map(String.init)], options: .init(listFormat: .comma))
  },
]

private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
  let start = DispatchTime.now().uptimeNanoseconds
  try body()
  return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}

func runScaling() throws {
  let env = ProcessInfo.processInfo.environment
  let sizes =
    env["SIZES"].map { $0.split(separator: ",").compactMap { Int($0) } }
    ?? [250, 500, 1000, 2000, 4000, 8000, 16000, 32000]
  precondition(!sizes.isEmpty && sizes.allSatisfy { $0 >= 2 }, "Provide sizes of at least 2")
  let runs = max(1, Int(env["RUNS"] ?? "") ?? 3)
  let budget = Double(env["BUDGET_MS"] ?? "") ?? 4000
  let only = env["ONLY"]?.lowercased()
  let checkScaling = env["CHECK_SCALING"] == "1"
  var checked = 0
  var failures: [String] = []

  print("Swift release build, 1 warm-up + median of \(runs) runs per size; budget \(Int(budget)) ms")
  print("| workload | size | ms | ×4 ratio |")
  print("|---|---:|---:|---:|")
  for workload in scalingWorkloads where only.map({ workload.name.lowercased().contains($0) }) ?? true {
    try workload.run(sizes.first ?? 250)  // warm-up
    var medians: [Int: Double] = [:]
    for size in sizes {
      var samples: [Double] = []
      for _ in 0..<runs { samples.append(try milliseconds { try workload.run(size) }) }
      samples.sort()
      let median = samples[samples.count / 2]
      medians[size] = median
      let growth = size.isMultiple(of: 4) ? medians[size / 4].map { median / max($0, 0.001) } : nil
      let ratio = growth.map { String(format: "%.1f", $0) } ?? ""
      if checkScaling, let growth, size >= 4000 {
        checked += 1
        if growth > 10 { failures.append("\(workload.name) at \(size): \(ratio)×") }
      }
      print(String(format: "| %@ | %d | %.2f | %@ |", workload.name, size, median, ratio))
      if median > budget {
        print("| \(workload.name) | larger sizes skipped (over budget) | | |")
        break
      }
    }
  }
  if checkScaling && (checked == 0 || !failures.isEmpty) {
    let message = checked == 0 ? "No 4× comparison at size 4000 or higher" : failures.joined(separator: "\n")
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
  }
}
