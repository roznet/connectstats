//  MIT License
//
//  Created on 01/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
//

import Foundation
import FitFileParser
import RZUtilsSwift

extension GCActivity {

    /// The whole of a file with several sports: the totals and averages of its sessions.
    func readMultisportTotals(_ interp: FITFitFileInterpret) {
        changeActivityType(GCActivityType.multisport())
        mergeSummaryData(interp.summaryValueFromStatsForMessage(messageType: FitMessageType.session, interval: nil))
    }

    /// Totals saved before #244 were wrong: read them again from the sessions of the FIT file, if it is still on
    /// the phone. Much faster than reading the whole file: no track points. On the thread that owns `db`.
    ///
    /// - Returns: false when there is no file to read: the activity stays queued.
    func recomputeMultisportTotalsFromCachedFile() -> Bool {
        for name in cachedFitFileNames() {
            guard let path = RZFileOrganizer.writeableFilePathIfExists(name),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)), data.count > 13 else { continue }
            let file = FitFile(data: data)
            let sessions = file.messages(forMessageType: FitMessageType.session)
            // Not a FIT file, an error page for instance
            guard !sessions.isEmpty else { continue }
            // With one session the totals were never computed here
            if sessions.count > 1 {
                let totals = GCActivity(id: activityId)
                totals.readMultisportTotals(FITFitFileInterpret(fitFile: file))
                // Not read here, and the update below copies it
                totals.garminSwimAlgorithm = garminSwimAlgorithm
                let changed = updateSummaryData(from: totals)
                if changed {
                    GCFieldsCalculated.addFields(self)
                }
                RZSLog.info("\(activityId) multisport totals read again from \(name), \(changed ? "changed" : "same")")
            }
            markMultisportTotalsRecomputed()
            return true
        }
        return false
    }
}

extension GCActivitiesOrganizer {

    /// Files to download at each launch for the totals that couldn't be recomputed without.
    private static let multisportDownloadsPerLaunch = 15

    /// Corrects once the totals of the multisport activities saved before #244 (queued by migration 16).
    /// All of them, not when they are opened, since lists and statistics show them too. One activity at a time
    /// on the worker, so that other work goes in between.
    ///
    /// - Parameters:
    ///   - worker: owns the db. nil in tests: then it is all done on return.
    ///   - download: asks the server for the file of an activity. Reading the answer corrects the totals and takes
    ///     the activity off the queue (`GCConnectStatsRequestFitFile`).
    @objc(recomputeMultisportTotalsOnWorker:download:)
    func recomputeMultisportTotals(worker: DispatchQueue?, download: @escaping (GCActivity) -> Void) {
        let db = self.db
        guard let ids = GCActivity.activityIds(withMultisportTotalsPendingIn: db), !ids.isEmpty else { return }
        RZSLog.info("\(ids.count) multisport activities to recompute")
        recomputeNext(ids[...], missing: [], db: db, worker: worker, download: download)
    }

    private func recomputeNext(_ ids: ArraySlice<String>, missing: [GCActivity], db: FMDatabase,
                               worker: DispatchQueue?, download: @escaping (GCActivity) -> Void) {
        let step = { [self] in
            // Another profile since: its own load starts this again, for its own db
            guard self.db === db else { return }
            guard let activityId = ids.first else {
                // Any of them, so that files the server fails to send don't keep the others waiting
                missing.shuffled().prefix(Self.multisportDownloadsPerLaunch).forEach(download)
                notify(onMainThread: nil)
                return
            }
            var missing = missing
            if let activity = self.activity(forId: activityId), activity.parentId == nil {
                if !activity.recomputeMultisportTotalsFromCachedFile() {
                    missing.append(activity)
                }
            } else {
                // Deleted since, or a leg, which has the totals of its own session
                GCActivity.removeMultisportTotalsPending(forId: activityId, in: db)
            }
            recomputeNext(ids.dropFirst(), missing: missing, db: db, worker: worker, download: download)
        }
        if let worker {
            worker.async(execute: step)
        } else {
            step()
        }
    }
}
