//
//  FITFitValueStatistics.swift
//  GarminConnect
//
//  Created by Brice Rosenzweig on 31/12/2016.
//  Copyright © 2016 Brice Rosenzweig. All rights reserved.
//

import Foundation
import FitFileParser

class FITFitValueStatistics: NSObject {

    enum StatsType : String {
        case avg = "avg", total = "total", min = "min", max = "max", count = "count"
    }
    
    /// Field these numbers come from
    let fieldKey : FitFieldKey

    var distanceMeters : Double = 0
    var timeSeconds : Double = 0
    
    var sum : GCNumberWithUnit? = nil
    var count : UInt = 0
    var max : GCNumberWithUnit? = nil
    var min : GCNumberWithUnit? = nil
    
    /// For an average of averages (laps, sessions): each one counts for its duration.
    /// Not used if one of them has no duration
    private var durationSum : Double = 0
    private var valueByDurationSum : Double = 0
    private var hasAllDurations = true

    init(fieldKey : FitFieldKey) {
        self.fieldKey = fieldKey
        super.init()
    }

    private var isAverage : Bool {
        return self.fieldKey.hasPrefix("avg_") || self.fieldKey.hasPrefix("enhanced_avg_")
    }
    
    func value(stats: StatsType, field: FitFieldKey?) -> GCNumberWithUnit?{
        
        switch stats {
        case StatsType.avg:
            if self.isAverage, self.hasAllDurations, self.durationSum > 0, let unit = self.sum?.unit {
                return GCNumberWithUnit(unit, andValue: self.valueByDurationSum / self.durationSum)
            }
            return self.sum?.numberWithUnitMultiplied(by: 1.0/Double(self.count))
        case StatsType.total:
            // A total of laps or sessions is the sum of theirs. Only a running value of the records,
            // such as distance, is the sum of the differences
            if let field = field, !self.fieldKey.hasPrefix("total_") {
                if field.hasSuffix("distance"){
                    return GCNumberWithUnit(GCUnit.meter(), andValue: self.distanceMeters)
                }
                else if field.hasSuffix("time"){
                    return GCNumberWithUnit(GCUnit.second(), andValue: self.timeSeconds)
                }else{
                    return self.sum
                }
            }else {
                return self.sum
            }
        case StatsType.count:
            return GCNumberWithUnit(GCUnit.dimensionless(), andValue: Double(self.count))
        case StatsType.max:
            return self.max
        case StatsType.min:
            return self.min
        }
    }
    
    func preferredStatisticsForField(fieldKey : FitFieldKey) -> [StatsType] {
        if( fieldKey.hasPrefix("total")){
            return [StatsType.total,StatsType.count]
        }else if( fieldKey.hasPrefix("max") || fieldKey.hasPrefix("avg") || fieldKey.hasPrefix("min") || fieldKey.hasPrefix( "enhanced" )){
            return [StatsType.avg,StatsType.count,StatsType.max,StatsType.min]
        }else{
            if let field = FITFitEnumMap.activityField(fromFitField: fieldKey, forActivityType: nil){
                if field.isWeightedAverage || field.isMax || field.isMin || field.validForGraph{
                    return [StatsType.avg,StatsType.count,StatsType.max,StatsType.min]
                }else if field.canSum {
                    return [StatsType.total,StatsType.count]
                }
            }
        }
        // fall back
        return [StatsType.count]
    }
    
    /// - Parameter duration: seconds the message covers, nil if it doesn't say (a record)
    func add(fieldValue: FitFieldValue, weight : FITFitStatisticsWeight, duration : Double? = nil){
        if let nu = fieldValue.numberWithUnit {
            self.count += 1
            self.timeSeconds += weight.time
            self.distanceMeters += weight.distance
            if sum == nil {
                self.sum = nu
            }else{
                self.sum = self.sum?.add(nu, weight: 1.0)
            }
            if let duration = duration, let unit = self.sum?.unit {
                self.durationSum += duration
                self.valueByDurationSum += nu.convert(to: unit).value * duration
            }else{
                self.hasAllDurations = false
            }
            if max == nil {
                self.max = nu
            }else{
                self.max = self.max?.maxNumber(nu)
            }
            if min == nil {
                self.min = nu
            }else{
                self.min = self.min?.minNumber(nu)
            }
        }
    }
    
    
}
