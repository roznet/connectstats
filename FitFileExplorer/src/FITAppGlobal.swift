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



import Cocoa
import FitFileParser
import RZUtilsSwift
import KeychainAccess


class FITAppGlobal {
    
    static let shared = FITAppGlobal()
    
    let settings : FITSettings
    let worker : DispatchQueue
    let downloadManager : FITDownloadManager
    let organizer : ActivitiesOrganizer
    let keychain : Keychain
    var parsingTypes : [URL:FitFile.ParsingType] = [:]
    
    private init() {
        settings = FITSettings(path: RZFileOrganizer.writeableFilePath("settings.json"))
        //keychain = KeychainWrapper(serviceName: "net.ro-z.FitFileExplorer", accessGroup: "net.ro-z.FitFileExplorer.accessGroup")
        keychain = Keychain(accessGroup:"net.ro-z.FitFileExplorer.KeychainGroup").accessibility(.afterFirstUnlock)
        worker = DispatchQueue.init(label: "net.ro-z.worker")
        organizer = ActivitiesOrganizer()
        // ephemeral: no copy of the answers in a cache
        downloadManager = FITDownloadManager(organizer: organizer, worker: worker, settings: settings, secrets: keychain,
                                             server: ConnectStatsServer.current(), session: URLSession(configuration: .ephemeral))
        
        let cache = GCFieldCache(db: nil, andLanguage: nil)
        GCField.setFieldCache(cache)
        GCFields.setFieldCache(cache)
    }
    
    static func downloadManager() -> FITDownloadManager {
        return self.shared.downloadManager
    }
}
