//
//  FITFitFieldsStatistics.swift
//  GarminConnect
//
//  Created by Brice Rosenzweig on 31/12/2016.
//  Copyright © 2016 Brice Rosenzweig. All rights reserved.
//

import Foundation
import FitFileParser

class FITFitFieldsStatistics: NSObject {

    var stats : [FitFieldKey:FITFitValueStatistics] = [:]

    func add(message : FitMessage, weight: FITFitStatisticsWeight) {
        let interp = message.interpretedFields()
        // avg_speed is distance by timer time, so that is the weight that gives it back for several laps
        let duration = (interp["total_timer_time"] ?? interp["total_elapsed_time"])?.numberWithUnit?.convert(to: GCUnit.second()).value

        for (key,value) in interp {
            let stat = stats[key] ?? FITFitValueStatistics(fieldKey: key)
            stats[key] = stat
            stat.add(fieldValue: value, weight: weight, duration: duration)
        }
    }
}
