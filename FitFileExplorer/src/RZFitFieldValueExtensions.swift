//  MIT License
//
//  Created on 24/12/2018 for ConnectStats
//
//  Copyright (c) 2018 Brice Rosenzweig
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
import RZUtils
import FitFileParser


extension FitFieldValue {
    
    var numberWithUnit : GCNumberWithUnit? {
        get {
            var rv : GCNumberWithUnit? = nil
            if let numunit = self.valueUnit {
                if let unit = GCUnit(forFitUnit: numunit.unit) {
                    rv = GCNumberWithUnit(unit: unit, andValue: numunit.value)
                }else{
                    rv = GCNumberWithUnit(unit: GCUnit(forAny: numunit.unit), andValue: numunit.value)
                }
            }else if let num = self.value {
                rv = GCNumberWithUnit(unit: GCUnit.dimensionless(), andValue: num)
            }
            return rv
        }
    }
    
    func coordinateToDMS(coord : CLLocationCoordinate2D) -> String {
        let latitude = coord.latitude
        let longitude = coord.longitude
        
        let latDegrees = abs(Int(latitude))
        let latMinutes = abs(Int((latitude * 3600).truncatingRemainder(dividingBy: 3600) / 60))
        let latSeconds = Double(abs((latitude * 3600).truncatingRemainder(dividingBy: 3600).truncatingRemainder(dividingBy: 60)))

        let lonDegrees = abs(Int(longitude))
        let lonMinutes = abs(Int((longitude * 3600).truncatingRemainder(dividingBy: 3600) / 60))
        let lonSeconds = Double(abs((longitude * 3600).truncatingRemainder(dividingBy: 3600).truncatingRemainder(dividingBy: 60) ))

        return String(format:"%d°%d'%05.2F%@ %d°%d'%05.2F%@",
                      latDegrees, latMinutes, latSeconds, latitude >= 0 ? "N" : "S",
                      lonDegrees, lonMinutes, lonSeconds, longitude >= 0 ? "E" : "W" )
                
    }
    func displayString() -> String {
        if let coordinate = coordinate {
            return self.coordinateToDMS(coord: coordinate)
        }else if let nu = self.numberWithUnit {
            return nu.formatDouble()
        }else if let name = name {
            return name
        }else if let time = time {
            return "\(time)"
        }else if let value = value {
            return "\(value)"
        }else{
            return "FitField(Error)"
        }
    }
    
    /// Quoted, for a name typed by someone: it can hold quotes, commas and new lines
    private static func csvQuoted(_ string : String) -> String {
        return "\"" + string.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Quoted only when needed, for what is usually a plain key
    static func csvText(_ string : String) -> String {
        return string.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) ? self.csvQuoted(string) : string
    }

    func csvColumns( col : FitFieldKey ) -> [FitFieldKey] {
        // size needs to be consistent with number of cols in csvValues
        if let nu = numberWithUnit {
            return [ Self.csvText("\(col)_\(nu.unit.key)") ]
        }else if coordinate != nil {
            return [ Self.csvText("\(col)_lat"), Self.csvText("\(col)_lon") ]
        }else{
            return [ Self.csvText(col) ]
        }
    }

    /// - Parameter ref: the value the columns were made from: gives the unit, and how many values to return
    func csvValues( ref : FitFieldValue? = nil) -> [String] {
        let rv = self.csvValues(unit: ref?.numberWithUnit?.unit)
        let size = (ref ?? self).coordinate != nil ? 2 : 1
        // Another kind of value than in the column: better none than the next ones in the wrong column
        return rv.count == size ? rv : Array(repeating: "", count: size)
    }

    private func csvValues( unit : GCUnit? ) -> [String] {
        if let co = coordinate {
            return [ "\(co.latitude)", "\(co.longitude)" ]
        }else if let nu = self.numberWithUnit {
            return [ "\((unit.map { nu.convert(to: $0) } ?? nu).value)" ]
        }else if let name = name {
            return [ Self.csvQuoted(name) ]
        }else if let time = time {
            // Unix TimeStamp, so can be imported in pandas w pd.to_datetime(df.index, unit='s')
            return [ "\(time.timeIntervalSince1970)" ]
        }else if let value = value {
            return [ "\(value)" ]
        }else{
            return [ "" ]
        }
    }

}
