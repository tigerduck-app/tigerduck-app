import Foundation
import MetricKit
import os

/// MetricKit's crash diagnostics, which it hands over at the next launch, as `CrashReport`s with
/// the account of the launch that crashed.
nonisolated final class CrashSubscriber: NSObject, MXMetricManagerSubscriber, Sendable {
    private let platform: String
    private let receive: @Sendable ([CrashReport]) -> Void

    init(platform: String, receive: @escaping @Sendable ([CrashReport]) -> Void) {
        self.platform = platform
        self.receive = receive
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let appImage = Bundle.main.object(forInfoDictionaryKey: "CFBundleExecutable") as? String ?? ""
        let reports = payloads.flatMap { payload in
            (payload.crashDiagnostics ?? []).compactMap { report(from: $0, in: payload, appImage: appImage) }
        }
        if !reports.isEmpty { receive(reports) }
    }

    private func report(from diagnostic: MXCrashDiagnostic, in payload: MXDiagnosticPayload, appImage: String) -> CrashReport? {
        let frames = CrashReport.frames(fromCallStackTree: diagnostic.callStackTree.jsonRepresentation(), appImage: appImage)
        guard !frames.isEmpty else {
            AppLogger.network.info("crash diagnostic without a readable call stack dropped")
            return nil
        }
        let meta = diagnostic.metaData
        return CrashReport(
            client_report_id: UUID().uuidString,
            user_id: LaunchAccounts.userId(ofLaunch: meta.pid, crashedAfter: payload.timeStampBegin),
            source: "metrickit",
            platform: platform,
            app_version: CrashReport.versionField(diagnostic.applicationVersion) {
                $0.isASCII && ($0.isLetter || $0.isNumber || ".+_-".contains($0))
            } ?? "0",
            app_build: CrashReport.versionField(meta.applicationBuildVersion) { ("!"..."~").contains($0) },
            os_version: CrashReport.line(meta.osVersion, max: 32),
            model: CrashReport.line(meta.deviceType, max: 64),
            exception_type: CrashReport.exceptionType(
                mach: diagnostic.exceptionType?.intValue,
                signal: diagnostic.signal?.intValue,
                objectiveC: diagnostic.exceptionReason?.exceptionName
            ),
            occurred_at: payload.timeStampEnd.formatted(.iso8601),
            frames: frames
        )
    }
}
