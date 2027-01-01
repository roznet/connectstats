//  MIT License
//
//  Created on 29/12/2026 for FitFileExplorer
//
//  Copyright (c) 2026 Brice Rosenzweig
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
import GenericJSON
import KeychainAccess
import RZUtils
import RZUtilsSwift

/// `settings.json` in the app's folder. Not for secrets
final class FITSettings {
    enum Key : String {
        /// Server the login below belongs to
        case server = "connectstats.server"
        case tokenId = "connectstats.token_id"
        case userId = "connectstats.cs_user_id"
        /// Database of the list on screen. Stays after a sign out, for the files already downloaded
        case listDatabase = "list.database"
        /// Garmin's username and password were deleted from the keychain (3.6)
        case garminLoginRemoved = "garmin.login_removed"
        /// List cache of an old version, to delete once signed in
        case garminListCache = "garmin.list_cache"
    }

    private var values : [String:JSON] = [:]
    private let path : String

    init(path : String) {
        self.path = path
        if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let read = try? JSONDecoder().decode(JSON.self, from: data) {
            self.values = read.objectValue ?? [:]
        }
    }

    /// Saved at each change
    subscript(key : Key) -> String? {
        get {
            return self.values[key.rawValue]?.stringValue
        }
        set {
            self.values[key.rawValue] = newValue.map { JSON.string($0) }
            self.save()
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(JSON.object(self.values))
            try data.write(to: URL(fileURLWithPath: self.path), options: .atomic)
        }catch{
            RZSLog.error("failed to save settings \(error)")
        }
    }
}

/// The keychain, or a dictionary in the tests: they can't use the keychain when not signed
protocol FITSecretStore {
    func secret(_ key : String) throws -> String?
    func setSecret(_ secret : String, key : String) throws
    func removeSecret(_ key : String) throws
}

extension Keychain : FITSecretStore {
    func secret(_ key : String) throws -> String? {
        return try self.get(key)
    }
    func setSecret(_ secret : String, key : String) throws {
        try self.set(secret, key: key)
    }
    func removeSecret(_ key : String) throws {
        try self.remove(key)
    }
}

/// Keeps the login: the token in the keychain by `token_id`, the ids in the settings
struct ServerLoginStore {
    let settings : FITSettings
    let secrets : FITSecretStore
    let server : ConnectStatsServer

    /// The server is part of the key, as a local one has the same small ids
    private func secretKey(tokenId : UInt) -> String {
        return "net.ro-z.FitFileExplorer.serverToken.\(self.server.baseUrl.absoluteString).\(tokenId)"
    }

    func load() -> ServerLogin? {
        guard self.settings[.server] == self.server.baseUrl.absoluteString,
              let tokenId = self.settings[.tokenId].flatMap({ UInt($0) }),
              let userId = self.settings[.userId].flatMap({ UInt($0) }) else {
            return nil
        }
        do {
            guard let token = try self.secrets.secret(self.secretKey(tokenId: tokenId)) else {
                return nil
            }
            return ServerLogin(tokenId: tokenId, userId: userId, serverToken: token)
        }catch{
            RZSLog.error("failed to read the login \(error)")
            return nil
        }
    }

    func save(_ login : ServerLogin) throws {
        try self.secrets.setSecret(login.serverToken, key: self.secretKey(tokenId: login.tokenId))
        self.settings[.server] = self.server.baseUrl.absoluteString
        self.settings[.tokenId] = String(login.tokenId)
        self.settings[.userId] = String(login.userId)
    }

    func clear(_ login : ServerLogin) {
        do {
            try self.secrets.removeSecret(self.secretKey(tokenId: login.tokenId))
        }catch{
            RZSLog.error("failed to delete the login \(error)")
        }
        self.settings[.server] = nil
        self.settings[.tokenId] = nil
        self.settings[.userId] = nil
    }

    func databaseFileName(for login : ServerLogin) -> String {
        if self.server.baseUrl == ConnectStatsServer.production.baseUrl {
            return "activities_cs_\(login.userId).db"
        }
        return "activities_cs_\(self.server.baseUrl.host ?? "debug")_\(login.userId).db"
    }
}

/// What versions up to 3.5 left behind, when they signed in to Garmin Connect
struct FITGarminCleanup {
    static let loginNameKey = "net.ro-z.FitFileExplorer.loginName"
    static let passwordKey = "net.ro-z.FitFileExplorer.loginPassword"

    let settings : FITSettings
    let secrets : FITSecretStore

    /// Name of the list's database in those versions
    static func databaseFileName(loginName : String) -> String {
        var invalidCharacters = CharacterSet(charactersIn: ":/")
        invalidCharacters.formUnion(CharacterSet.newlines)
        invalidCharacters.formUnion(CharacterSet.illegalCharacters)
        invalidCharacters.formUnion(CharacterSet.controlCharacters)
        return "activities_\(loginName.components(separatedBy: invalidCharacters).joined(separator: "")).db"
    }

    /// Once, at the first launch: deletes Garmin's username and password. Tried again at the next
    /// launch if the keychain refuses. The old list stays on screen until the first sign in to the server
    func removeLogin() {
        guard self.settings[.garminLoginRemoved] == nil else {
            return
        }
        let loginName = (try? self.secrets.secret(Self.loginNameKey)) ?? "default"
        let database = Self.databaseFileName(loginName: loginName)
        if self.settings[.listDatabase] == nil, RZFileOrganizer.writeableFilePathIfExists(database) != nil {
            self.settings[.listDatabase] = database
        }
        if RZFileOrganizer.writeableFilePathIfExists("\(loginName).json") != nil {
            self.settings[.garminListCache] = "\(loginName).json"
        }
        do {
            try self.secrets.removeSecret(Self.loginNameKey)
            try self.secrets.removeSecret(Self.passwordKey)
            self.settings[.garminLoginRemoved] = "yes"
        }catch{
            RZSLog.error("failed to delete the Garmin login \(error)")
        }
    }

    /// Once signed in to the server: these lists are in Garmin Connect's format, which nothing reads any more.
    /// The FIT files and the old database stay
    func removeListCaches() {
        if let cache = self.settings[.garminListCache] {
            RZFileOrganizer.removeEditableFile(cache)
            self.settings[.garminListCache] = nil
        }
        for file in RZFileOrganizer.writeableFiles(matching: { $0.hasPrefix("last_modern_search_") && $0.hasSuffix(".json") }) {
            RZFileOrganizer.removeEditableFile(file)
        }
    }
}
