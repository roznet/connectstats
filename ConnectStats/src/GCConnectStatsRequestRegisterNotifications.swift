//  MIT License
//
//  Created on 08/05/2021 for ConnectStats
//
//  Copyright (c) 2021 Brice Rosenzweig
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

import UIKit
import RZUtilsSwift

class GCConnectStatsRequestRegisterNotifications : GCConnectStatsRequest, @unchecked Sendable {
    override var urlDescription : String! {
        let path = GCWebConnectStatsRegisterNotification(GCAppGlobal.webConnectsStatsConfig())
        return path
    }
        
    @objc override func preparedUrlRequest() -> URLRequest? {
        #if GC_USE_SANDBOX_APN
        // if using sandbox, skip registration in prod as can't use prod apn from debug build
        // and it would be impossible to log in as password/token don't match prod/dev
        if( GCAppGlobal.webConnectsStatsConfig() == gcWebConnectStatsConfig.productionConnectStatsApp){
            RZSLog.info("Disabling notification register because DEBUG build")
            return nil
        }
        #endif
        
        if self.isSignedIn(){
            let path = GCWebConnectStatsRegisterNotification(GCAppGlobal.webConnectsStatsConfig())
            let type : UInt = GCAppGlobal.profile().pushNotificationType.rawValue
            var params : [AnyHashable: Any] = [
                "token_id": self.tokenId,
                "notification_device_token": GCAppGlobal.profile().configGet(CONFIG_NOTIFICATION_DEVICE_TOKEN, defaultValue: "") ?? "",
                "notification_enabled" :  GCAppGlobal.profile().pushNotificationEnabled,
                "notification_push_type" : type,
            ]
            for (key, value) in Self.extraParameters {
                params[key] = value
            }
            return self.preparedUrlRequest(path, params: params)
        }
        return nil
    }
    
    /// Sent with the device token (here and in validateuser): the APNs environment of this
    /// build, so the server picks the right APNs host, and the units for the push text.
    /// Servers before roznet/connectstats_server#13 ignore them.
    @objc static var extraParameters : [String:String] {
        #if GC_USE_SANDBOX_APN
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        let system = GCUnit.getGlobalSystem()
        let imperial = system == .imperial || (system == .default && Locale.current.measurementSystem == .us)
        return [
            "notification_environment" : environment,
            "notification_units" : imperial ? "imperial" : "metric",
        ]
    }

    /// What the server last confirmed: token, environment and units
    static let registeredSignatureKey = "GCNotificationRegisteredSignature"

    static func registrationSignature(token : String) -> String {
        let extra = Self.extraParameters
        return [token, extra["notification_environment"] ?? "", extra["notification_units"] ?? ""].joined(separator: "|")
    }

    /// Register again when the token is the same but what goes with it changed: the units
    /// setting, or an app upgrade from a version that never sent environment and units.
    /// Main thread.
    @objc static func registerIfChanged() {
        guard GCAppGlobal.profile().pushNotificationEnabled else {
            return
        }
        let token = GCAppGlobal.profile().configGet(CONFIG_NOTIFICATION_DEVICE_TOKEN, defaultValue: "") ?? ""
        guard !token.isEmpty else {
            return
        }
        if UserDefaults.standard.string(forKey: Self.registeredSignatureKey) != Self.registrationSignature(token: token) {
            RZSLog.info("Notification registration out of date, sending it again")
            GCAppGlobal.web().add(GCConnectStatsRequestRegisterNotifications())
        }
    }

    /// Get a device token if notifications are on in the app.
    /// prompt: ask iOS for permission if never asked (when the user turns notifications on,
    /// or signs in). At launch it is false: no permission prompt out of context.
    @objc static func register(prompt : Bool){
        guard GCAppGlobal.profile().pushNotificationEnabled else {
            return
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings() {
            setting in
            switch setting.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                DispatchQueue.main.async {
                    RZSLog.info("Push notification authorized, registering")
                    // This will call didregister on app delegate and create a request if the token changed
                    UIApplication.shared.registerForRemoteNotifications()
                }
            case .notDetermined:
                if prompt {
                    RZSLog.info("connectstats enabled requesting notification")
                    center.requestAuthorization(options: [.alert,.badge,.sound]){
                        granted, error in
                        if granted {
                            DispatchQueue.main.async {
                                RZSLog.info("Push notification granted, registering")
                                UIApplication.shared.registerForRemoteNotifications()
                            }
                        }else{
                            RZSLog.info("Push notification not granted, disabling \(String(describing: error))")
                            Self.disableInApp()
                        }
                    }
                }else{
                    RZSLog.info("Push notification permission not asked yet")
                }
            default:
                RZSLog.info("Push notification not authorized, disabling")
                Self.disableInApp()
            }
        }
    }

    /// iOS refused notifications: turn the setting off and tell the server
    private static func disableInApp() {
        DispatchQueue.main.async {
            if GCAppGlobal.profile().pushNotificationType != .none {
                GCAppGlobal.profile().pushNotificationType = .none
                GCAppGlobal.saveSettings()
                GCAppGlobal.web().add(GCConnectStatsRequestRegisterNotifications())
            }
        }
    }
    
    
    
    struct NotificationConfirmation : Codable {
        var cs_user_id : Int
        var device_token : String
        var push_type : Int
        var enabled : Int
    
    }
    
    @objc override func process() {
        guard let str = self.theString else{
            // before logged in, just didn't actually talk to server, success trivially
            self.processDone()
            return
        }
        
        guard let data = str.data(using: .utf8)
        else {
            RZSLog.info("invalid data skipping registration")
            self.processDone()
            return
        }
        
        guard self.checkNoErrors()
        else {
            RZSLog.info("Failed to fetch skipping background update")
            self.processDone()
            return
        }
        do {
            let confirmation = try JSONDecoder().decode(NotificationConfirmation.self, from: data)
            RZSLog.info("Notification confirmed push_type=\(confirmation.push_type) for device=\(confirmation.device_token)")
            let token = GCAppGlobal.profile().configGet(CONFIG_NOTIFICATION_DEVICE_TOKEN, defaultValue: "") ?? ""
            if !token.isEmpty {
                UserDefaults.standard.set(Self.registrationSignature(token: token), forKey: Self.registeredSignatureKey)
            }
        }catch{
            RZSLog.info("Notification not confirmed \(String(describing: self.theString)) \(error)")
        }
        
        self.processDone()
    }
    
    @objc static func ensureDbStructure(db : FMDatabase) {
        GCWebRequestCache.ensureDbStructure(db: db)
    }
    
}
