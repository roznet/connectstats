//
//  FITMapViewController.swift
//  GarminConnect
//
//  Created by Brice Rosenzweig on 19/11/2016.
//  Copyright © 2016 Brice Rosenzweig. All rights reserved.
//

import Cocoa
import MapKit
import FitFileParser

class FITMapViewController: NSViewController,MKMapViewDelegate {

    @IBOutlet weak var mapView: MKMapView?
    
    var selectionContext : FITSelectionContext?
    
    var fitFile : FitFile? {
        return self.selectionContext?.fitFile
    }

    func setup(selectionContext : FITSelectionContext){
        self.selectionContext = selectionContext
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
    }
    
    override func viewWillAppear() {
        super.viewWillAppear()
        self.mapView?.delegate = self
        self.update()

        if let selectionContext = self.selectionContext {
            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(selectionContextChanged(notification:)),
                                                   name: FITSelectionContext.kFITNotificationFieldSelectionChanged,
                                                   object: selectionContext)
            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(selectionContextChanged(notification:)),
                                                   name: FITSelectionContext.kFITNotificationMessageTypeChanged,
                                                   object: selectionContext)
            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(messageSelectionChanged(notification:)),
                                                   name: FITSelectionContext.kFITNotificationMessageSelectionChanged,
                                                   object: selectionContext)
        }
    }
    
    override func viewWillDisappear() {
        NotificationCenter.default.removeObserver(self)
        super.viewWillDisappear()
    }
    
    @objc func selectionContextChanged(notification : Notification){
        self.update()
    }

    @objc func messageSelectionChanged(notification : Notification){
        self.updateMarker()
    }
    
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        switch overlay {
        case let mapOverlay as GCMapGradientPathOverlay:
            return GCMapGradientPathOverlayView(overlay: mapOverlay)
        default:
            return MKOverlayRenderer()
        }
    }
    
    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case let mapAnnotation as GCMapAnnotation:
            let rv = MKMarkerAnnotationView(annotation: mapAnnotation, reuseIdentifier: "GCMapAnnotation")
            rv.markerTintColor = .systemGreen
            return rv
        default:
            return MKAnnotationView()
        }
    }
    
    func update(){
        guard let selectionContext = self.selectionContext else {
            return
        }
        
        if self.mapView != nil {
            self.mapView?.delegate = self
            
            if  let locationField = selectionContext.selectedLocationField{
                let interp = selectionContext.interp
                let messageType = selectionContext.messageType
                if let coords = interp.coordinatePoints(messageType: messageType, field: locationField){
                    self.mapView!.removeOverlays(self.mapView!.overlays)
                    
                    var holders : [GCMapRouteLogicPointHolder] = []
                    
                    for coord in coords {
                        if let holder = GCMapRouteLogicPointHolder(coord, color: NSColor.blue, start: false){
                            holders.append(holder)
                        }
                    }
                    let overlay = GCMapGradientPathOverlay()
                    overlay.points = holders
                    overlay.calculateBoundingMapRect()
                    self.mapView?.addOverlay(overlay)
                    
                    self.mapView?.setVisibleMapRect(overlay.boundingMapRect, animated: true)
                }
            }
        }
        self.updateMarker()
    }

    /// Only the marker: another message of the same track mustn't zoom the map out
    func updateMarker(){
        guard let mapView = self.mapView, let selectionContext = self.selectionContext else {
            return
        }
        mapView.removeAnnotations(mapView.annotations)
        if let locationField = selectionContext.selectedLocationField,
           let co = selectionContext.message?.coordinate(field: locationField) {
            mapView.addAnnotation(GCMapAnnotation(coord: co, title: "Current", andType: gcMapAnnotation.lap))
        }
    }
}
