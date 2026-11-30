//  MIT License
//
//  Created on 26/07/2020 for ConnectStats
//
//  Copyright (c) 2020 Brice Rosenzweig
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



import UIKit

class GCStatsMultiFieldConfigViewController: UIViewController {
    @IBOutlet var viewChoiceSegment: UISegmentedControl!
    @IBOutlet var calendarAggregationSegment: UISegmentedControl!
    @IBOutlet var viewConfigSegment: UISegmentedControl!
    @IBOutlet var periodSegment: UISegmentedControl!
    @IBOutlet var graphTypeSegment: UISegmentedControl!
    
    
    @IBOutlet var previewTableView: UITableView!
    
    @objc var multiFieldViewController : GCStatsMultiFieldViewController?
    
    override func viewDidLoad() {
        super.viewDidLoad()

        // Do any additional setup after loading the view.
        self.previewTableView.dataSource = self.multiFieldViewController
        self.previewTableView.delegate = self.multiFieldViewController
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.multiFieldViewController?.updateCallback = {
            self.previewTableView.reloadData()
        }
        self.synchronizeConfigToView()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        self.multiFieldViewController?.updateCallback = nil
    }
    @IBAction func done(_ sender: Any) {
        self.multiFieldViewController?.updateCallback = nil
        self.multiFieldViewController?.notifyCallBack(self, info: RZDependencyInfo())
        self.dismiss(animated: true, completion: nil)
    }
    
    @IBAction func changeSegment(_ sender: UISegmentedControl) {
        self.synchronizeViewToConfig(segment: sender)
    }
    
    func synchronizeConfigToView() {
        if let multiFieldConfig : GCStatsMultiFieldConfig = self.multiFieldViewController?.multiFieldConfig {
            switch multiFieldConfig.viewChoice {
            case gcViewChoice.summary:
                viewChoiceSegment.selectedSegmentIndex = 0
                viewConfigSegment.isEnabled = false
                calendarAggregationSegment.isEnabled = false
                periodSegment.isEnabled = false
            case gcViewChoice.calendar:
                viewChoiceSegment.selectedSegmentIndex = 1
                viewConfigSegment.isEnabled = true
                calendarAggregationSegment.isEnabled = true
                periodSegment.isEnabled = true
                periodSegment.setEnabled(true, forSegmentAt: 2)
            case gcViewChoice.fields:
                viewChoiceSegment.selectedSegmentIndex = 2
                viewConfigSegment.isEnabled = true
                calendarAggregationSegment.isEnabled = true
                periodSegment.isEnabled = true
                periodSegment.setEnabled(false, forSegmentAt: 2)

            @unknown default:
                viewChoiceSegment.selectedSegmentIndex = 0
            }
            switch multiFieldConfig.viewConfig {
            case gcStatsViewConfig.all:
                viewConfigSegment.selectedSegmentIndex = 0
            case gcStatsViewConfig.last3M:
                viewConfigSegment.selectedSegmentIndex = 1
            case gcStatsViewConfig.last6M:
                viewConfigSegment.selectedSegmentIndex = 2
            case gcStatsViewConfig.last1Y:
                viewConfigSegment.selectedSegmentIndex = 3
            default:
                viewConfigSegment.isEnabled = false
            }
            
            switch  multiFieldConfig.calendarConfig.calendarUnit {
            case NSCalendar.Unit.weekOfYear:
                calendarAggregationSegment.selectedSegmentIndex = 0
                viewConfigSegment.setEnabled(true, forSegmentAt: 1)
                viewConfigSegment.setEnabled(true, forSegmentAt: 2)
                viewConfigSegment.setEnabled(true, forSegmentAt: 3)
            case NSCalendar.Unit.month:
                calendarAggregationSegment.selectedSegmentIndex = 1
                viewConfigSegment.setEnabled(false, forSegmentAt: 1)
                viewConfigSegment.setEnabled(true, forSegmentAt: 2)
                viewConfigSegment.setEnabled(true, forSegmentAt: 3)
            case NSCalendar.Unit.year:
                calendarAggregationSegment.selectedSegmentIndex = 2
                viewConfigSegment.setEnabled(false, forSegmentAt: 1)
                viewConfigSegment.setEnabled(false, forSegmentAt: 2)
                viewConfigSegment.setEnabled(false, forSegmentAt: 3)
            default:
                if multiFieldConfig.calendarConfig.calendarUnit == kCalendarUnitNone {
                    calendarAggregationSegment.selectedSegmentIndex = 3
                }else{
                    calendarAggregationSegment.selectedSegmentIndex = 0
                }
            }
            switch multiFieldConfig.calendarConfig.periodType {
            case gcPeriodType.calendar:
                periodSegment.selectedSegmentIndex = 0;
            case gcPeriodType.rolling:
                periodSegment.selectedSegmentIndex = 1;
            case gcPeriodType.toDate:
                periodSegment.selectedSegmentIndex = 2;
            default:
                periodSegment.selectedSegmentIndex = 0;
            }
            
            switch multiFieldConfig.graphChoice {
            case gcGraphChoice.cumulative:
                graphTypeSegment.selectedSegmentIndex = 0;
            default:
                graphTypeSegment.selectedSegmentIndex = 1;
            }
        }
    }
    
    func synchronizeViewToConfig(segment : UISegmentedControl) {
        if let currentMultiFieldConfig : GCStatsMultiFieldConfig = self.multiFieldViewController?.multiFieldConfig,
            let multiFieldConfig = GCStatsMultiFieldConfig.fieldListConfig(from: currentMultiFieldConfig) {
            let viewIndex = self.viewChoiceSegment.selectedSegmentIndex
            if viewIndex == 0 {
                multiFieldConfig.viewChoice = gcViewChoice.summary
            }else if viewIndex == 1{
                multiFieldConfig.viewChoice = gcViewChoice.calendar
                if( multiFieldConfig.calendarConfig.calendarUnit == kCalendarUnitNone){
                    multiFieldConfig.calendarConfig.calendarUnit = NSCalendar.Unit.weekOfYear
                }
                if( multiFieldConfig.viewConfig == gcStatsViewConfig.unused){
                    multiFieldConfig.viewConfig = gcStatsViewConfig.all;
                }
            }else if viewIndex == 2{
                multiFieldConfig.viewChoice = gcViewChoice.fields
                if( multiFieldConfig.viewConfig == gcStatsViewConfig.unused){
                    multiFieldConfig.viewConfig = gcStatsViewConfig.all;
                }
            }
            let filterIndex = self.viewConfigSegment.selectedSegmentIndex
            if filterIndex == 0 {
                multiFieldConfig.viewConfig = gcStatsViewConfig.all
            }else if filterIndex == 1{
                multiFieldConfig.viewConfig = gcStatsViewConfig.last3M
            }else if filterIndex == 2{
                multiFieldConfig.viewConfig = gcStatsViewConfig.last6M
            }else if filterIndex == 3{
                multiFieldConfig.viewConfig = gcStatsViewConfig.last1Y
            }
            let calendarIndex = calendarAggregationSegment.selectedSegmentIndex
            if calendarIndex == 0{
                multiFieldConfig.calendarConfig.calendarUnit = NSCalendar.Unit.weekOfYear
            }else if calendarIndex == 1{
                multiFieldConfig.calendarConfig.calendarUnit = NSCalendar.Unit.month
            }else if calendarIndex == 2{
                multiFieldConfig.calendarConfig.calendarUnit = NSCalendar.Unit.year
            }else if calendarIndex == 3{
                if( multiFieldConfig.viewChoice == gcViewChoice.fields){
                    multiFieldConfig.calendarConfig.calendarUnit = kCalendarUnitNone
                }
            }
            let periodIndex = periodSegment.selectedSegmentIndex
            if periodIndex == 0{
                multiFieldConfig.calendarConfig.periodType = gcPeriodType.calendar
            }else if periodIndex == 1{
                multiFieldConfig.calendarConfig.periodType = gcPeriodType.rolling
            }else if periodIndex == 2{
                multiFieldConfig.calendarConfig.periodType = gcPeriodType.toDate
            }
            let graphIndex = graphTypeSegment.selectedSegmentIndex
            if graphIndex == 0{
                multiFieldConfig.graphChoice = gcGraphChoice.cumulative
            }else{
                multiFieldConfig.graphChoice = gcGraphChoice.barGraph
            }
            self.multiFieldViewController?.setup(forFieldListConfig: multiFieldConfig)
            self.synchronizeConfigToView()
        }
    }
   
    /*
    // MARK: - Navigation

    // In a storyboard-based application, you will often want to do a little preparation before navigation
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        // Get the new view controller using segue.destination.
        // Pass the selected object to the new view controller.
    }
    */

}

// MARK: - Volt & Cobalt Modern Stats Dashboard (CoreGraphics Pill Bars + Smooth Area Curve)

private enum GCStatsModernPalette {
    static let bg = UIColor(red: 0x0E/255.0, green: 0x10/255.0, blue: 0x15/255.0, alpha: 1.0)
    static let segBg = UIColor(red: 0x14/255.0, green: 0x17/255.0, blue: 0x20/255.0, alpha: 1.0)
    static let card = UIColor(red: 0x18/255.0, green: 0x1B/255.0, blue: 0x24/255.0, alpha: 1.0)
    static let border = UIColor(red: 0x25/255.0, green: 0x2A/255.0, blue: 0x38/255.0, alpha: 1.0)
    static let volt = UIColor(red: 0xE2/255.0, green: 0xFA/255.0, blue: 0x48/255.0, alpha: 1.0)
    static let cobalt = UIColor(red: 0x5B/255.0, green: 0x8C/255.0, blue: 0xFF/255.0, alpha: 1.0)
    static let cobaltTop = UIColor(red: 0x72/255.0, green: 0x9F/255.0, blue: 0xFF/255.0, alpha: 1.0)
    static let cobaltBottom = UIColor(red: 0x41/255.0, green: 0x6F/255.0, blue: 0xE6/255.0, alpha: 1.0)
    static let cyan = UIColor(red: 0x38/255.0, green: 0xD9/255.0, blue: 0xF5/255.0, alpha: 1.0)
    static let coral = UIColor(red: 0xFF/255.0, green: 0x8A/255.0, blue: 0x5B/255.0, alpha: 1.0)
    static let text = UIColor(red: 0xF4/255.0, green: 0xF6/255.0, blue: 0xFA/255.0, alpha: 1.0)
    static let muted = UIColor(red: 0x8E/255.0, green: 0x98/255.0, blue: 0xAE/255.0, alpha: 1.0)
    static let inkDark = UIColor(red: 0x0E/255.0, green: 0x10/255.0, blue: 0x15/255.0, alpha: 1.0)
}

private struct GCStatsBarItem {
    let label: String
    let value: Double
    let valueText: String
}

private class GCModernPillBarChartView: UIView {
    var items: [GCStatsBarItem] = [] {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        contentMode = .redraw
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !items.isEmpty else { return }

        let topReserve: CGFloat = 26
        let bottomReserve: CGFloat = 22
        let chartHeight = max(20, rect.height - topReserve - bottomReserve)
        let count = items.count
        let slotW = rect.width / CGFloat(count)
        let barW = min(24.0, max(10.0, slotW * 0.48))

        let maxVal = items.map(\.value).max() ?? 0
        var peakIdx = -1
        if maxVal > 0 {
            peakIdx = items.firstIndex(where: { $0.value == maxVal }) ?? -1
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let cobaltColors = [GCStatsModernPalette.cobaltTop.cgColor, GCStatsModernPalette.cobaltBottom.cgColor] as CFArray
        let cobaltGradient = CGGradient(colorsSpace: colorSpace, colors: cobaltColors, locations: [0.0, 1.0])

        for (i, item) in items.enumerated() {
            let centerX = slotW * (CGFloat(i) + 0.5)
            let trackRect = CGRect(x: centerX - barW / 2.0, y: topReserve, width: barW, height: chartHeight)
            let trackPath = UIBezierPath(roundedRect: trackRect, cornerRadius: barW / 2.0)
            UIColor.white.withAlphaComponent(0.05).setFill()
            trackPath.fill()

            let isPeak = (i == peakIdx && maxVal > 0)
            if item.value > 0 && maxVal > 0 {
                let ratio = CGFloat(item.value / maxVal)
                let fillH = max(barW, chartHeight * ratio)
                let fillRect = CGRect(x: trackRect.minX, y: trackRect.maxY - fillH, width: barW, height: fillH)
                let fillPath = UIBezierPath(roundedRect: fillRect, cornerRadius: barW / 2.0)

                ctx.saveGState()
                if isPeak {
                    ctx.setShadow(offset: .zero, blur: 10, color: GCStatsModernPalette.volt.withAlphaComponent(0.35).cgColor)
                    GCStatsModernPalette.volt.setFill()
                    fillPath.fill()
                } else if let grad = cobaltGradient {
                    fillPath.addClip()
                    ctx.drawLinearGradient(grad,
                                           start: CGPoint(x: fillRect.midX, y: fillRect.minY),
                                           end: CGPoint(x: fillRect.midX, y: fillRect.maxY),
                                           options: [])
                }
                ctx.restoreGState()

                // Peak value pill badge above the tallest bar
                if isPeak && !item.valueText.isEmpty {
                    let badgeFont = UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)
                    let badgeAttrs: [NSAttributedString.Key: Any] = [
                        .font: badgeFont,
                        .foregroundColor: GCStatsModernPalette.inkDark
                    ]
                    let textSize = (item.valueText as NSString).size(withAttributes: badgeAttrs)
                    let pillW = textSize.width + 14
                    let pillH: CGFloat = 19
                    var pillX = centerX - pillW / 2.0
                    pillX = max(2, min(rect.width - pillW - 2, pillX))
                    let pillY = max(1, fillRect.minY - pillH - 6)
                    let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
                    let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillH / 2.0)
                    GCStatsModernPalette.volt.setFill()
                    pillPath.fill()

                    let textRect = CGRect(x: pillRect.minX + 7, y: pillRect.minY + (pillH - textSize.height) / 2.0, width: textSize.width, height: textSize.height)
                    (item.valueText as NSString).draw(in: textRect, withAttributes: badgeAttrs)
                }
            }

            // Bottom label
            let lblFont = UIFont.systemFont(ofSize: 10.5, weight: isPeak ? .bold : .semibold)
            let lblColor = isPeak ? GCStatsModernPalette.volt : GCStatsModernPalette.muted
            let lblAttrs: [NSAttributedString.Key: Any] = [.font: lblFont, .foregroundColor: lblColor]
            let lblSize = (item.label as NSString).size(withAttributes: lblAttrs)
            let lblRect = CGRect(x: centerX - lblSize.width / 2.0, y: rect.height - 16, width: lblSize.width, height: 14)
            (item.label as NSString).draw(in: lblRect, withAttributes: lblAttrs)
        }
    }
}

private class GCModernSmoothCurveView: UIView {
    var values: [Double] = [] {
        didSet { setNeedsDisplay() }
    }
    var strokeColor: UIColor = GCStatsModernPalette.coral {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        contentMode = .redraw
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        // Subtle dashed horizontal gridlines
        ctx.saveGState()
        GCStatsModernPalette.border.setStroke()
        ctx.setLineWidth(1.0)
        ctx.setLineDash(phase: 0, lengths: [3, 4])
        for frac in [0.25, 0.62] as [CGFloat] {
            let y = rect.height * frac
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: rect.width, y: y))
            ctx.strokePath()
        }
        ctx.restoreGState()

        guard values.count >= 2 else {
            let msg = "Données insuffisantes sur la période"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: GCStatsModernPalette.muted
            ]
            let sz = (msg as NSString).size(withAttributes: attrs)
            (msg as NSString).draw(at: CGPoint(x: (rect.width - sz.width) / 2, y: (rect.height - sz.height) / 2), withAttributes: attrs)
            return
        }

        let minV = values.min() ?? 0
        let maxV = values.max() ?? 1
        let span = max(1.0, maxV - minV)
        let padY: CGFloat = 14
        let usableH = max(10, rect.height - padY * 2)
        let stepX = rect.width / CGFloat(values.count - 1)

        var points: [CGPoint] = []
        var peakIdx = 0
        for (i, v) in values.enumerated() {
            let x = CGFloat(i) * stepX
            let norm = CGFloat((v - minV) / span)
            let y = rect.height - padY - norm * usableH
            points.append(CGPoint(x: x, y: y))
            if v >= values[peakIdx] { peakIdx = i }
        }

        // Smooth cubic bezier path
        let linePath = UIBezierPath()
        linePath.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let p0 = i > 0 ? points[i - 1] : points[i]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = (i + 2 < points.count) ? points[i + 2] : points[i + 1]

            let cp1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6.0, y: p1.y + (p2.y - p0.y) / 6.0)
            let cp2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6.0, y: p2.y - (p3.y - p1.y) / 6.0)
            linePath.addCurve(to: p2, controlPoint1: cp1, controlPoint2: cp2)
        }

        // Area gradient fill under curve
        if let areaPath = linePath.copy() as? UIBezierPath {
            areaPath.addLine(to: CGPoint(x: points.last!.x, y: rect.height))
            areaPath.addLine(to: CGPoint(x: points.first!.x, y: rect.height))
            areaPath.close()

            ctx.saveGState()
            areaPath.addClip()
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let colors = [strokeColor.withAlphaComponent(0.32).cgColor, strokeColor.withAlphaComponent(0.0).cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: rect.height), options: [])
            }
            ctx.restoreGState()
        }

        // Stroke curve
        linePath.lineWidth = 3.0
        linePath.lineCapStyle = .round
        linePath.lineJoinStyle = .round
        strokeColor.setStroke()
        linePath.stroke()

        // Highlight peak dot
        let peakPt = points[peakIdx]
        let dotRect = CGRect(x: peakPt.x - 5, y: peakPt.y - 5, width: 10, height: 10)
        let dotPath = UIBezierPath(ovalIn: dotRect)
        strokeColor.setFill()
        dotPath.fill()
        GCStatsModernPalette.card.setStroke()
        dotPath.lineWidth = 2.0
        dotPath.stroke()
    }
}

@objc class GCStatsDashboardView: UIView {
    @objc static let preferredHeight: CGFloat = 588.0

    private enum Period: Int {
        case week = 0
        case month = 1
        case year = 2
    }

    private var selectedPeriod: Period = .week
    private weak var lastOrganizer: GCActivitiesOrganizer?
    private var lastActivityType: String?

    private let segContainer = UIView()
    private var segButtons: [UIButton] = []

    private let kpiDistVal = UILabel()
    private let kpiTimeVal = UILabel()
    private let kpiCountVal = UILabel()

    private let barCard = UIView()
    private let barTitleLabel = UILabel()
    private let barSubLabel = UILabel()
    private let barChartView = GCModernPillBarChartView()

    private let curveCard = UIView()
    private let curveTitleLabel = UILabel()
    private let curveSubLabel = UILabel()
    private let curveView = GCModernSmoothCurveView()

    private let rec1Val = UILabel()
    private let rec1Lbl = UILabel()
    private let rec2Val = UILabel()
    private let rec2Lbl = UILabel()
    private let moreHeaderLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        backgroundColor = .clear

        // 1. Segmented Period Bar (Semaine / Mois / Année)
        segContainer.backgroundColor = GCStatsModernPalette.segBg
        segContainer.layer.cornerRadius = 19
        segContainer.layer.borderWidth = 1
        segContainer.layer.borderColor = GCStatsModernPalette.border.cgColor
        segContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(segContainer)

        let segStack = UIStackView()
        segStack.axis = .horizontal
        segStack.distribution = .fillEqually
        segStack.spacing = 4
        segStack.translatesAutoresizingMaskIntoConstraints = false
        segContainer.addSubview(segStack)

        for (idx, title) in ["Semaine", "Mois", "Année"].enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.setTitle(title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
            btn.layer.cornerRadius = 15
            btn.layer.cornerCurve = .continuous
            btn.addTarget(self, action: #selector(handlePeriodTap(_:)), for: .touchUpInside)
            segStack.addArrangedSubview(btn)
            segButtons.append(btn)
        }
        updateSegmentStyles()

        // 2. 3 KPI mini-cards
        let kpiStack = UIStackView(arrangedSubviews: [
            makeKpiCard(symbol: "bolt.fill", tint: GCStatsModernPalette.volt, valueLabel: kpiDistVal, caption: "Distance"),
            makeKpiCard(symbol: "clock.fill", tint: GCStatsModernPalette.cobalt, valueLabel: kpiTimeVal, caption: "Temps actif"),
            makeKpiCard(symbol: "trophy.fill", tint: GCStatsModernPalette.cyan, valueLabel: kpiCountVal, caption: "Séances")
        ])
        kpiStack.axis = .horizontal
        kpiStack.distribution = .fillEqually
        kpiStack.spacing = 8
        kpiStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(kpiStack)

        // 3. Pill Bar Chart Card
        styleCard(barCard)
        addSubview(barCard)

        barTitleLabel.font = .systemFont(ofSize: 14.5, weight: .bold)
        barTitleLabel.textColor = GCStatsModernPalette.text
        barTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        barCard.addSubview(barTitleLabel)

        barSubLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        barSubLabel.textColor = GCStatsModernPalette.muted
        barSubLabel.textAlignment = .right
        barSubLabel.translatesAutoresizingMaskIntoConstraints = false
        barCard.addSubview(barSubLabel)

        barChartView.translatesAutoresizingMaskIntoConstraints = false
        barCard.addSubview(barChartView)

        // 4. Smooth Curve Card
        styleCard(curveCard)
        addSubview(curveCard)

        curveTitleLabel.font = .systemFont(ofSize: 14.5, weight: .bold)
        curveTitleLabel.textColor = GCStatsModernPalette.text
        curveTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        curveCard.addSubview(curveTitleLabel)

        curveSubLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        curveSubLabel.textColor = GCStatsModernPalette.coral
        curveSubLabel.textAlignment = .right
        curveSubLabel.translatesAutoresizingMaskIntoConstraints = false
        curveCard.addSubview(curveSubLabel)

        curveView.translatesAutoresizingMaskIntoConstraints = false
        curveCard.addSubview(curveView)

        // 5. Records row
        let recStack = UIStackView(arrangedSubviews: [
            makeRecordCard(symbol: "flame.fill", tint: GCStatsModernPalette.volt, valueLabel: rec1Val, captionLabel: rec1Lbl),
            makeRecordCard(symbol: "gauge.with.needle.fill", tint: GCStatsModernPalette.cobalt, valueLabel: rec2Val, captionLabel: rec2Lbl)
        ])
        recStack.axis = .horizontal
        recStack.distribution = .fillEqually
        recStack.spacing = 8
        recStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(recStack)

        // 6. Section label for Brice's detailed graphs below
        moreHeaderLabel.text = "ANALYSES AVANCÉES"
        moreHeaderLabel.font = .systemFont(ofSize: 11.5, weight: .bold)
        moreHeaderLabel.textColor = GCStatsModernPalette.muted
        moreHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(moreHeaderLabel)

        NSLayoutConstraint.activate([
            segContainer.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            segContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            segContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            segContainer.heightAnchor.constraint(equalToConstant: 38),

            segStack.topAnchor.constraint(equalTo: segContainer.topAnchor, constant: 4),
            segStack.bottomAnchor.constraint(equalTo: segContainer.bottomAnchor, constant: -4),
            segStack.leadingAnchor.constraint(equalTo: segContainer.leadingAnchor, constant: 4),
            segStack.trailingAnchor.constraint(equalTo: segContainer.trailingAnchor, constant: -4),

            kpiStack.topAnchor.constraint(equalTo: segContainer.bottomAnchor, constant: 12),
            kpiStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            kpiStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            kpiStack.heightAnchor.constraint(equalToConstant: 82),

            barCard.topAnchor.constraint(equalTo: kpiStack.bottomAnchor, constant: 10),
            barCard.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            barCard.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            barCard.heightAnchor.constraint(equalToConstant: 190),

            barTitleLabel.topAnchor.constraint(equalTo: barCard.topAnchor, constant: 13),
            barTitleLabel.leadingAnchor.constraint(equalTo: barCard.leadingAnchor, constant: 14),
            barSubLabel.centerYAnchor.constraint(equalTo: barTitleLabel.centerYAnchor),
            barSubLabel.trailingAnchor.constraint(equalTo: barCard.trailingAnchor, constant: -14),

            barChartView.topAnchor.constraint(equalTo: barTitleLabel.bottomAnchor, constant: 8),
            barChartView.leadingAnchor.constraint(equalTo: barCard.leadingAnchor, constant: 10),
            barChartView.trailingAnchor.constraint(equalTo: barCard.trailingAnchor, constant: -10),
            barChartView.bottomAnchor.constraint(equalTo: barCard.bottomAnchor, constant: -10),

            curveCard.topAnchor.constraint(equalTo: barCard.bottomAnchor, constant: 10),
            curveCard.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            curveCard.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            curveCard.heightAnchor.constraint(equalToConstant: 144),

            curveTitleLabel.topAnchor.constraint(equalTo: curveCard.topAnchor, constant: 13),
            curveTitleLabel.leadingAnchor.constraint(equalTo: curveCard.leadingAnchor, constant: 14),
            curveSubLabel.centerYAnchor.constraint(equalTo: curveTitleLabel.centerYAnchor),
            curveSubLabel.trailingAnchor.constraint(equalTo: curveCard.trailingAnchor, constant: -14),

            curveView.topAnchor.constraint(equalTo: curveTitleLabel.bottomAnchor, constant: 8),
            curveView.leadingAnchor.constraint(equalTo: curveCard.leadingAnchor, constant: 14),
            curveView.trailingAnchor.constraint(equalTo: curveCard.trailingAnchor, constant: -14),
            curveView.bottomAnchor.constraint(equalTo: curveCard.bottomAnchor, constant: -12),

            recStack.topAnchor.constraint(equalTo: curveCard.bottomAnchor, constant: 10),
            recStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            recStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            recStack.heightAnchor.constraint(equalToConstant: 64),

            moreHeaderLabel.topAnchor.constraint(equalTo: recStack.bottomAnchor, constant: 14),
            moreHeaderLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
        ])
    }

    private func styleCard(_ v: UIView) {
        v.backgroundColor = GCStatsModernPalette.card
        v.layer.cornerRadius = 20
        v.layer.cornerCurve = .continuous
        v.layer.borderWidth = 1
        v.layer.borderColor = GCStatsModernPalette.border.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
    }

    private func makeKpiCard(symbol: String, tint: UIColor, valueLabel: UILabel, caption: String) -> UIView {
        let card = UIView()
        card.backgroundColor = GCStatsModernPalette.card
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = GCStatsModernPalette.border.cgColor

        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        let iv = UIImageView(image: UIImage(systemName: symbol, withConfiguration: cfg))
        iv.tintColor = tint
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 16.5, weight: .bold)
        valueLabel.textColor = GCStatsModernPalette.text
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.72
        valueLabel.translatesAutoresizingMaskIntoConstraints = false

        let cap = UILabel()
        cap.text = caption
        cap.font = .systemFont(ofSize: 10.5, weight: .medium)
        cap.textColor = GCStatsModernPalette.muted
        cap.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(iv)
        card.addSubview(valueLabel)
        card.addSubview(cap)

        NSLayoutConstraint.activate([
            iv.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
            iv.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            iv.widthAnchor.constraint(equalToConstant: 16),
            iv.heightAnchor.constraint(equalToConstant: 16),

            valueLabel.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 6),
            valueLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            valueLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),

            cap.topAnchor.constraint(equalTo: valueLabel.bottomAnchor, constant: 2),
            cap.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            cap.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
        ])
        return card
    }

    private func makeRecordCard(symbol: String, tint: UIColor, valueLabel: UILabel, captionLabel: UILabel) -> UIView {
        let card = UIView()
        card.backgroundColor = GCStatsModernPalette.card
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = GCStatsModernPalette.border.cgColor

        let badge = UIView()
        badge.backgroundColor = tint.withAlphaComponent(0.15)
        badge.layer.cornerRadius = 10
        badge.layer.cornerCurve = .continuous
        badge.translatesAutoresizingMaskIntoConstraints = false

        let cfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        let iv = UIImageView(image: UIImage(systemName: symbol, withConfiguration: cfg))
        iv.tintColor = tint
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(iv)

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        valueLabel.textColor = GCStatsModernPalette.text
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.78
        valueLabel.translatesAutoresizingMaskIntoConstraints = false

        captionLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        captionLabel.textColor = GCStatsModernPalette.muted
        captionLabel.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(badge)
        card.addSubview(valueLabel)
        card.addSubview(captionLabel)

        NSLayoutConstraint.activate([
            badge.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            badge.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            badge.widthAnchor.constraint(equalToConstant: 34),
            badge.heightAnchor.constraint(equalToConstant: 34),

            iv.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            valueLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            valueLabel.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 10),
            valueLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

            captionLabel.topAnchor.constraint(equalTo: valueLabel.bottomAnchor, constant: 2),
            captionLabel.leadingAnchor.constraint(equalTo: valueLabel.leadingAnchor),
            captionLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])
        return card
    }

    private func updateSegmentStyles() {
        for btn in segButtons {
            let active = (btn.tag == selectedPeriod.rawValue)
            btn.backgroundColor = active ? GCStatsModernPalette.volt : .clear
            btn.setTitleColor(active ? GCStatsModernPalette.inkDark : GCStatsModernPalette.muted, for: .normal)
        }
    }

    @objc private func handlePeriodTap(_ sender: UIButton) {
        guard let next = Period(rawValue: sender.tag) else { return }
        selectedPeriod = next
        updateSegmentStyles()
        if let org = lastOrganizer {
            update(with: org, activityType: lastActivityType)
        }
    }

    @objc func update(with organizer: GCActivitiesOrganizer, activityType: String?) {
        self.lastOrganizer = organizer
        self.lastActivityType = activityType

        let filtered: [GCActivity]
        if let t = activityType, !t.isEmpty, t != GC_TYPE_ALL {
            filtered = organizer.activities.filter { $0.activityType == t }
        } else {
            filtered = organizer.activities.filter { $0.activityType != GC_TYPE_DAY }
        }

        let cal = Calendar.current
        let anchorDate: Date
        if let latest = filtered.first?.date {
            // If latest activity is within 30 days of today, anchor on today; otherwise anchor on latest activity for demo/historical DBs
            anchorDate = Date().timeIntervalSince(latest) < 30 * 86400 ? Date() : latest
        } else {
            anchorDate = Date()
        }

        let windowStart: Date
        switch selectedPeriod {
        case .week:
            windowStart = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: anchorDate)) ?? anchorDate
        case .month:
            windowStart = cal.date(byAdding: .day, value: -27, to: cal.startOfDay(for: anchorDate)) ?? anchorDate
        case .year:
            windowStart = cal.date(byAdding: .month, value: -11, to: cal.startOfDay(for: anchorDate)) ?? anchorDate
        }

        let windowActivities = filtered.filter { $0.date >= windowStart && $0.date <= anchorDate.addingTimeInterval(86400) }

        var totalDistM: Double = 0
        var totalDurS: Double = 0
        var maxDistM: Double = 0
        var maxSpeedMps: Double = 0
        var bestSpeedAct: GCActivity? = nil
        var hrPoints: [Double] = []
        var speedPoints: [Double] = []

        for act in windowActivities.reversed() {
            let d = act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDistance)
            let dur = act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDuration)
            let hr = act.summaryFieldValue(inStoreUnit: gcFieldFlag.weightedMeanHeartRate)
            let spd = act.summaryFieldValue(inStoreUnit: gcFieldFlag.weightedMeanSpeed)
            if d > 0 {
                totalDistM += d
                if d > maxDistM { maxDistM = d }
            }
            if dur > 0 { totalDurS += dur }
            if hr > 30 { hrPoints.append(hr) }
            if spd > 0 {
                speedPoints.append(spd)
                if spd > maxSpeedMps {
                    maxSpeedMps = spd
                    bestSpeedAct = act
                }
            }
        }

        // KPIs
        let distKm = totalDistM / 1000.0
        if distKm >= 100 {
            kpiDistVal.text = "\(Int(distKm.rounded())) km"
        } else if distKm >= 0.1 {
            kpiDistVal.text = String(format: "%.1f km", distKm).replacingOccurrences(of: ".", with: ",")
        } else {
            kpiDistVal.text = "—"
        }

        let totalMin = Int((totalDurS / 60.0).rounded())
        let h = totalMin / 60
        let m = totalMin % 60
        kpiTimeVal.text = h > 0 ? String(format: "%dh %02dm", h, m) : "\(m) min"
        kpiCountVal.text = "\(windowActivities.count)"

        // Build buckets for pill bar chart
        let useDistance = (totalDistM >= 100)
        barTitleLabel.text = useDistance ? "Distance parcourue" : "Temps d'entraînement"
        var buckets: [GCStatsBarItem] = []

        switch selectedPeriod {
        case .week:
            barSubLabel.text = "7 jours"
            let dayLetters = ["D", "L", "M", "M", "J", "V", "S"]
            for offset in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: offset, to: windowStart) else { continue }
                let nextDay = cal.date(byAdding: .day, value: 1, to: day) ?? day
                var sum: Double = 0
                for act in windowActivities where act.date >= day && act.date < nextDay {
                    sum += useDistance ? act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDistance) / 1000.0
                                       : act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDuration) / 60.0
                }
                let wd = cal.component(.weekday, from: day) - 1
                let lbl = (wd >= 0 && wd < dayLetters.count) ? dayLetters[wd] : "·"
                let valStr = useDistance ? String(format: "%.1f km", sum).replacingOccurrences(of: ".", with: ",") : "\(Int(sum.rounded())) min"
                buckets.append(GCStatsBarItem(label: lbl, value: sum, valueText: valStr))
            }
        case .month:
            barSubLabel.text = "4 semaines"
            let labels = ["S-3", "S-2", "S-1", "Act."]
            for w in 0..<4 {
                guard let wStart = cal.date(byAdding: .day, value: w * 7, to: windowStart),
                      let wEnd = cal.date(byAdding: .day, value: (w + 1) * 7, to: windowStart) else { continue }
                var sum: Double = 0
                for act in windowActivities where act.date >= wStart && act.date < wEnd {
                    sum += useDistance ? act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDistance) / 1000.0
                                       : act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDuration) / 60.0
                }
                let valStr = useDistance ? String(format: "%.0f km", sum) : "\(Int(sum.rounded())) min"
                buckets.append(GCStatsBarItem(label: labels[w], value: sum, valueText: valStr))
            }
        case .year:
            barSubLabel.text = "12 mois"
            let monthLetters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
            for mOff in 0..<12 {
                guard let mDate = cal.date(byAdding: .month, value: mOff, to: windowStart) else { continue }
                let mComps = cal.dateComponents([.year, .month], from: mDate)
                var sum: Double = 0
                for act in windowActivities {
                    let ac = cal.dateComponents([.year, .month], from: act.date)
                    if ac.year == mComps.year && ac.month == mComps.month {
                        sum += useDistance ? act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDistance) / 1000.0
                                           : act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDuration) / 60.0
                    }
                }
                let mIdx = (mComps.month ?? 1) - 1
                let lbl = (mIdx >= 0 && mIdx < monthLetters.count) ? monthLetters[mIdx] : "·"
                let valStr = useDistance ? String(format: "%.0f km", sum) : "\(Int((sum / 60.0).rounded()))h"
                buckets.append(GCStatsBarItem(label: lbl, value: sum, valueText: valStr))
            }
        }
        barChartView.items = buckets

        // Curve card: Heart Rate preferred, fallback to Speed
        if hrPoints.count >= 2 {
            let avgHr = hrPoints.reduce(0, +) / Double(hrPoints.count)
            curveTitleLabel.text = "Fréquence cardiaque"
            curveSubLabel.text = "\(Int(avgHr.rounded())) bpm moy."
            curveSubLabel.textColor = GCStatsModernPalette.coral
            curveView.strokeColor = GCStatsModernPalette.coral
            curveView.values = Array(hrPoints.suffix(16))
        } else if speedPoints.count >= 2 {
            curveTitleLabel.text = "Évolution vitesse"
            curveSubLabel.text = "\(speedPoints.count) séances"
            curveSubLabel.textColor = GCStatsModernPalette.cyan
            curveView.strokeColor = GCStatsModernPalette.cyan
            curveView.values = Array(speedPoints.suffix(16))
        } else {
            curveTitleLabel.text = "Fréquence cardiaque"
            curveSubLabel.text = "—"
            curveSubLabel.textColor = GCStatsModernPalette.muted
            curveView.values = []
        }

        // Records
        rec1Lbl.text = "Plus longue"
        if maxDistM >= 100 {
            rec1Val.text = String(format: "%.1f km", maxDistM / 1000.0).replacingOccurrences(of: ".", with: ",")
        } else {
            rec1Val.text = "—"
        }

        rec2Lbl.text = "Meilleure allure"
        if let act = bestSpeedAct, maxSpeedMps > 0 {
            let nu = GCNumberWithUnit(name: "mps", andValue: maxSpeedMps).convert(to: act.speedDisplayUnit)
            rec2Val.text = nu.description
        } else {
            rec2Val.text = "—"
        }
    }
}
