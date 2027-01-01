//  MIT License
//
//  Created on 06/01/2019 for FitFileExplorer
//
//  Copyright (c) 2019 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//



import Foundation
import CoreLocation
import GenericJSON
import RZUtils
import RZUtilsSwift
import FMDB
import FitFileParser

typealias ActivityId = String

/// Never changes: the list is read on the main thread while the worker builds the next one
final class Activity {
    let activityId : ActivityId
    let activityType : GCActivityType
    let time : Date
    var activityTypeAsString : String {
        
        return self.activityType.primary().key
    }
    let numbers : [String:GCNumberWithUnit]
    let labels  : [String:String]
    let dates   : [String:Date]
    let coordinates : [String:CLLocationCoordinate2D]

    var fitFilePath : URL? {
        if let fp = RZFileOrganizer.writeableFilePathIfExists("\(self.activityId).fit"){
            return URL(fileURLWithPath: fp)
        }
        return nil
    }
    var downloaded : Bool {
        return fitFilePath != nil
    }

    /// The server's id of the activity, to ask for its FIT file. nil for one listed by a version before 3.6
    var serverActivityId : String? {
        return self.labels[ConnectStatsSummaryInterpreter.Label.serverActivityId]
    }

    private let originalJson : [String:JSON]
    
    /// A sample: holds the fields of a list, not an activity
    init(sampleNumbers : [String:GCNumberWithUnit] = [:], labels : [String:String] = [:], dates : [String:Date] = [:],
         coordinates : [String:CLLocationCoordinate2D] = [:]) {
        self.activityId = "__sample__"
        self.activityType = GCActivityType.all()
        self.numbers = sampleNumbers
        self.labels = labels
        self.dates = dates
        self.coordinates = coordinates
        self.time = Date()
        self.originalJson = [:]
    }

    /// An activity of the server's `search` answer. nil without an id or a start time
    init?(json:[String:JSON]) {
        let interp = ConnectStatsSummaryInterpreter(json: json)
        guard let activityId = interp.activityId, let startTime = interp.startTime else {
            RZSLog.error("activity without id or start time: \(interp.labels())")
            return nil
        }
        self.activityId = activityId
        self.activityType = interp.activityType
        self.time = startTime
        self.numbers = interp.numbers()
        self.labels = interp.labels()
        self.dates = interp.dates()
        self.coordinates = interp.coordinates()
        self.originalJson = interp.json
    }
    
    init?(res:FMResultSet, units:[String:GCUnit]) {
        
        if let all = res.resultDictionary,
           let activityId = res.string(forColumn: "activityId"),
           let activityTypeKey = res.string(forColumn: "activityType"),
           let date = res.date(forColumn: "time"){
            self.activityId = activityId
            self.activityType = GCActivityType(forKey: activityTypeKey)
            self.time = date
            self.originalJson = [:]
            
            var bld_numbers : [String:GCNumberWithUnit] = [:]
            var bld_dates   : [String:Date] = [:]
            var bld_labels  : [String:String] = [:]
            var bld_coord   : [String:CLLocationCoordinate2D] = [:]
            
            for (key,obj) in all {
                if let key = key as? String {
                    if key != "activityId" && key != "activityType" && key != "time" {
                        if let num = obj as? NSNumber {
                            if key.hasSuffix("_lat") {
                                if let lon = all[ key.replacingOccurrences(of: "_lat", with: "_lon") ] as? NSNumber{
                                    let coordkey = key.replacingOccurrences(of: "_lat", with: "")
                                    bld_coord[coordkey] = CLLocationCoordinate2D(latitude: num.doubleValue, longitude: lon.doubleValue)
                                }
                            }else if( !key.hasSuffix( "_lon")){
                                if let unit = units[key] {
                                    bld_numbers[key] = GCNumberWithUnit(unit, andValue: num.doubleValue)
                                }else{
                                    // must be date
                                    bld_dates[key] = res.date(forColumn: key)
                                }
                            }
                        }else if let str = obj as? NSString {
                            bld_labels[key] = String(str)
                        }else if let dat = obj as? Date {
                            bld_dates[key] = dat
                        }else if let _ = obj as? NSNull {
                            //skip null
                        }else{
                            RZSLog.warning( "unexpected obj \(key)=\(obj)" )
                        }
                    }
                }else{
                    RZSLog.warning( "unexpected key \(key)=\(obj)" )
                }
            }
            
            self.numbers = bld_numbers
            self.coordinates = bld_coord
            self.dates = bld_dates
            self.labels = bld_labels
            
        }else{
            return nil
        }
    }

    /// Whether the other one, of the same id, has other values
    func differs(from other:Activity) -> Bool {
        return self.numbers != other.numbers || self.labels != other.labels || self.dates != other.dates
            || self.coordinates.mapValues { [ $0.latitude, $0.longitude ] } != other.coordinates.mapValues { [ $0.latitude, $0.longitude ] }
    }

    func json() throws -> JSON {
        // JSON(_: Any) throws on values that are already JSON, so build the case directly
        return .object(self.originalJson)
    }
    
    /// A sample with the fields of both
    func merged(with:Activity) -> Activity {
        return Activity(sampleNumbers: self.numbers.merging(with.numbers) { (_,new) in new },
                        labels: self.labels.merging(with.labels) { (_,new) in new },
                        dates: self.dates.merging(with.dates) { (_,new) in new },
                        coordinates: self.coordinates.merging(with.coordinates) { (_,new) in new })
    }

    func allValues() -> [FitFieldKey:FitFieldValue] {
        var rv : [FitFieldKey:FitFieldValue] = [:]
        
        rv["activityId"] = FitFieldValue(withName: self.activityId)
        rv["activityType"] = FitFieldValue(withName: self.activityTypeAsString)
        rv["time"] = FitFieldValue(withTime: self.time)
        
        _ = self.labels.map { rv[$0.key] = FitFieldValue(withName: $0.value)}
        _ = self.numbers.map { rv[$0.key] = FitFieldValue(withValue: $0.value.value, andUnit: $0.value.unit.key)}
        _ = self.coordinates.map { rv[$0.key] = FitFieldValue(latitude: $0.value.latitude, longitude: $0.value.longitude) }
        _ = self.dates.map { rv[$0.key] = FitFieldValue(withTime: $0.value )}
        
        return rv
    }
    
    func allKeysOrdered() -> [FitFieldKey] {
        var rv : [FitFieldKey] = ["activityId", "activityType", "time"]
        
        rv.append(contentsOf: self.dates.keys.sorted())
        rv.append(contentsOf: self.labels.keys.sorted())
        rv.append(contentsOf: self.coordinates.keys.sorted())
        rv.append(contentsOf: self.numbers.keys.sorted())

        return rv
    }
    
}

extension Activity {
    
    func activityTableName() -> String {
        return "activities"
    }
    
    func fieldTableName() -> String {
        return "units"
    }
    
    func executeQuery( db : FMDatabase, query:String, params:[AnyHashable:Any]) -> FMResultSet? {
        let res = db.executeQuery(query, withParameterDictionary: params)
        if( res == nil){
            let msg = db.lastErrorMessage()
            RZSLog.error("Query Failed with error \(msg), Query \(query)")
        }
        return res
    }

    @discardableResult
    func executeUpdate( db : FMDatabase, query:String, params:[AnyHashable:Any]) -> Bool {
        let rv = db.executeUpdate(query, withParameterDictionary: params)
        if( !rv ){
            let msg = db.lastErrorMessage()
            RZSLog.error("Update Failed with error \(msg), Statement \(query)")
        }
        return rv
    }

    
    func ensureTables(db : FMDatabase) {
        let tableName = self.activityTableName()
        let fieldTableName = self.fieldTableName()
        
        if( !db.tableExists(tableName)) {
            self.executeUpdate( db: db, query: "CREATE TABLE \(tableName) (activityId TEXT PRIMARY KEY, activityType TEXT, time REAL)", params: [:])
        }
        
        if( !db.tableExists(fieldTableName)){
            self.executeUpdate(db: db, query: "CREATE TABLE \(fieldTableName) (name TEXT PRIMARY KEY, unit TEXT)", params: [:])
        }
        
        var cols : [String:String] = [:]
        if let res : FMResultSet = db.getTableSchema(tableName) {
            while (res.next()) {
                if let type = res.string(forColumn: "type"),
                   let name = res.string(forColumn: "name"){
                    cols[ name ] = type
                }
            }
        }
        
        if let res = self.executeQuery(db: db, query: "SELECT * FROM \(fieldTableName)", params: [:]) {
            while( res.next()){
                if let unit = res.string(forColumn: "unit"),
                   let name = res.string(forColumn: "name"){
                    cols[ name ] = unit
                }
            }
        }
        
        for (key,nu) in self.numbers {
            if cols[key] == nil {
                self.executeUpdate(db: db, query: "ALTER TABLE \(tableName) ADD COLUMN \(key) REAL DEFAULT NULL", params: [:] )
                self.executeUpdate(db: db, query: "INSERT INTO \(fieldTableName) (name,unit) VALUES ('\(key)','\(nu.unit.key)')", params: [:])
            }
        }
        for (key,_) in self.dates {
            if cols[key] == nil {
                self.executeUpdate(db: db, query: "ALTER TABLE \(tableName) ADD COLUMN \(key) REAL DEFAULT NULL", params: [:])
            }
        }
        
        for (key,_) in self.labels {
            if cols[key] == nil {
                self.executeUpdate(db: db, query: "ALTER TABLE \(tableName) ADD COLUMN \(key) TEXT DEFAULT NULL", params: [:])
            }
        }
        
        for (key,_) in self.coordinates {
            for suf in ["_lat", "_lon"] {
                let sufkey = key + suf
                if cols[sufkey] == nil {
                    self.executeUpdate(db: db, query: "ALTER TABLE \(tableName) ADD COLUMN \(sufkey) REAL DEFAULT NULL", params: [:])
                }
            }
        }
    }
    
    func remove(from db : FMDatabase){
        db.executeUpdate("DELETE FROM \(self.activityTableName()) WHERE activityId = ?", withArgumentsIn: [ self.activityId ])
    }
    
    func insert(db : FMDatabase, units : [String:GCUnit]) {
        var params : [AnyHashable:Any] = [:]
        var columNames : [String] = ["activityId", "activityType", "time"]
        
        params["activityId"] = self.activityId
        params["activityType"] = self.activityType.key
        params["time"] = self.time
        
        for (key,val) in self.numbers {
            if let unit = units[key] {
                let converted = val.convert(to: unit)
                params[key] = NSNumber(value: converted.value)
                columNames.append(key)
            }
        }
        for (key,val) in self.dates {
            params[key] = val
            columNames.append( key)
        }
        
        for (key,val) in self.labels {
            params[key] = val
            columNames.append( key )
        }
        

        for (key,val) in self.coordinates {
            params[key+"_lat"] = Double(val.latitude)
            params[key+"_lon"] = Double(val.longitude)
            columNames.append( key + "_lat" )
            columNames.append( key + "_lon" )
        }
        
        let colNamesExpr = columNames.joined(separator: ",")
        let valExpr = columNames.map { ":\($0)" }.joined(separator: ",")
        
        let statement = "INSERT INTO activities (\(colNamesExpr)) VALUES (\(valExpr))"
        
        self.executeUpdate(db: db, query: statement, params: params)
    }
    
}
