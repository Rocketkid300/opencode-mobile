import ComposableArchitecture
import Foundation
import SwiftUI
import Testing
@testable import OpenCode

/// Polls something an effect changes outside a store's own actions, every `step`
/// for up to `timeout`. Whether it came true; wrap in `#expect` to require it.
@discardableResult
func eventually(
  timeout: CompatDuration = .seconds(3),
  step: CompatDuration = .milliseconds(10),
  yield: Bool = false,
  wallClock: Bool = false,
  isolation: isolated (any Actor)? = #isolation,
  _ condition: () -> Bool
) async -> Bool {
  if wallClock {
    let deadline = CompatContinuousClock.now + timeout
    while !condition(), CompatContinuousClock.now < deadline {
      if yield { await Task.yield() }
      try? await CompatTask.sleep(for: step)
    }
    return condition()
  }
  let attempts = max(1, Int((timeout / step).rounded()))
  for _ in 0..<attempts {
    if condition() { return true }
    if yield { await Task.yield() }
    try? await CompatTask.sleep(for: step)
  }
  return condition()
}

nonisolated func resolveRepoRoot(filePath: StaticString = #filePath) throws -> URL {
  var roots: [URL] = [
    URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent().deletingLastPathComponent(),
    URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
  ]
  // Fleet builds remap #filePath to /^src for the shared compilation cache.
  if let root = ProcessInfo.processInfo.environment["OPENCODE_TEST_REPO_ROOT"] {
    roots.insert(URL(fileURLWithPath: root), at: 0)
  }
  if let dyldPaths = ProcessInfo.processInfo.environment["DYLD_FRAMEWORK_PATH"]?
    .split(separator: ":")
    .map(String.init)
  {
    for raw in dyldPaths {
      var dir = URL(fileURLWithPath: raw)
      for _ in 0..<8 {
        if dir.lastPathComponent == "Build" {
          let mapURL = dir.appendingPathComponent("Intermediates.noindex/OpenCode.build/Debug-iphonesimulator/OpenCode.build/compilation-prefix-map.json")
          if let data = try? Data(contentsOf: mapURL),
             let map = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            if let wt = map["/^wt"] { roots.append(URL(fileURLWithPath: wt)) }
            if let src = map["/^src"] { roots.append(URL(fileURLWithPath: src)) }
          }
        }
        if dir.lastPathComponent == "dd" {
          roots.append(dir.deletingLastPathComponent().appendingPathComponent("src"))
        }
        let parent = dir.deletingLastPathComponent()
        if parent.lastPathComponent == "dd" {
          roots.append(
            parent.deletingLastPathComponent()
              .appendingPathComponent("src")
              .appendingPathComponent(dir.lastPathComponent)
          )
        }
        dir = parent
      }
    }
  }
  for candidate in roots {
    if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("Project.swift").path)
      || FileManager.default.fileExists(atPath: candidate.appendingPathComponent("project.yml").path)
    {
      return candidate
    }
  }
  return roots[0]
}

extension ArrivingText {
  /// Legacy N-copy implementation kept only for paired before/after CPU benchmarking in `TranscriptCPUBenchmarkTests`.
  static func legacyShowing(
    _ text: AttributedString,
    arrival: TranscriptTextReveal.Arrival?,
    of active: [TranscriptTextReveal.Arrival]
  ) -> AttributedString {
    var result = text
    let characters = result.characters
    let count = characters.count
    let starts = active.map(\.offset).sorted()
    func index(_ offset: Int) -> AttributedString.Index {
      characters.index(characters.startIndex, offsetBy: min(max(offset, 0), count))
    }
    func hide(_ range: Range<AttributedString.Index>) {
      guard !range.isEmpty else { return }
      // Hidden text keeps its layout and draws no background (`ArrivingText.hide`).
      result[range].foregroundColor = .clear
      result[range][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = nil
      result[range][AttributeScopes.UIKitAttributes.BackgroundColorAttribute.self] = nil
    }
    if let arrival {
      let end = starts.first { $0 > arrival.offset } ?? count
      hide(characters.startIndex..<index(arrival.offset))
      hide(index(end)..<characters.endIndex)
    } else if let first = starts.first {
      hide(index(first)..<characters.endIndex)
    }
    return result
  }
}

nonisolated extension OpenCodeClient {
  static let idleNow: @Sendable (OpenCodeServer, String) async throws(OpenCodeClientError) -> Void = { _, _ in }

  static let neverIdle: @Sendable (OpenCodeServer, String) async throws(OpenCodeClientError) -> Void = { _, _ in
    try? await CompatTask.sleep(for: .seconds(3600))
  }

  static let idleNotUnderTest: @Sendable (OpenCodeServer, String) async throws(OpenCodeClientError) -> Void = { _, _ throws(OpenCodeClientError) in
    throw OpenCodeClientError(message: "Idle wait not under test")
  }
}

/// Stepped advance for `ScriptedClock` (defined in NetworkRetryTests.swift):
/// moves `now` to each due waiter's deadline in turn, yielding so woken
/// tasks can re-sleep with deadlines still inside the advance, until none
/// are due at or before the target. The sync `advance(by:)` jumps straight
/// to the target; converted TestClock sites (ramp/detector polls) need this.
extension ScriptedClock {
  func advanceStepping(by duration: CompatDuration) async {
    let target = state.withLock { $0.now + duration }
    for _ in 0..<1_000_000 {
      let due = state.withLock { state -> [Waiter] in
        guard let next = state.waiters.map(\.deadline).min(), next <= target else { return [] }
        state.now = max(state.now, next)
        let due = state.waiters.filter { $0.deadline <= state.now }
        state.waiters.removeAll { $0.deadline <= state.now }
        return due
      }
      if due.isEmpty { break }
      due.forEach { $0.continuation.resume() }
      await Task.yield()
    }
    state.withLock { $0.now = max($0.now, target) }
    let due = state.withLock { state -> [Waiter] in
      let due = state.waiters.filter { $0.deadline <= state.now }
      state.waiters.removeAll { $0.deadline <= state.now }
      return due
    }
    due.forEach { $0.continuation.resume() }
    if !due.isEmpty { await Task.yield() }
  }

}
