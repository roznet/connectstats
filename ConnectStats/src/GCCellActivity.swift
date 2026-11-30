//  MIT License
//
//  Created on 15/10/2020 for ConnectStats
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

class GCCellActivity: UITableViewCell {
    @IBOutlet var borderView: GCCellRoundedPatternView!
    @IBOutlet var leftBorderView: GCCellRoundedPatternView!
    @IBOutlet var iconView: UIImageView!
    @IBOutlet var bottomLabel: UILabel!
    
    @IBOutlet var leftFieldValues: GCCellFieldValueColumnView!
    @IBOutlet var rightFieldValues: GCCellFieldValueColumnView!
    
    @IBOutlet var today: UILabel!
    @IBOutlet var date: UILabel!
    @IBOutlet var time: UILabel!
    @IBOutlet var year: UILabel!
    
    override func awakeFromNib() {
        super.awakeFromNib()
        // Initialization code
        
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)

        // Configure the view for the selected state
    }
    
    
    @objc func setup(for activity : GCActivity){
        self.backgroundColor = UIColor.systemBackground
        self.leftFieldValues.backgroundColor = UIColor.clear
        self.rightFieldValues.backgroundColor = UIColor.clear
        
        self.leftFieldValues.clearFieldAndNumbers()
        self.rightFieldValues.clearFieldAndNumbers()
        
        self.borderView.insideColor = GCViewConfig.cellBackgroundDarker(forActivity: activity)
        self.leftBorderView.insideColor = GCViewConfig.cellBackgroundLighter(forActivity: activity)
        self.borderView.borderColor = GCViewConfig.textColor(forActivity: activity)
        self.leftBorderView.borderColor = GCViewConfig.textColor(forActivity: activity)
        self.borderView.lineWidth = 1.0
        self.borderView.borderColor = GCViewConfig.colorForRoundedBorder()
        
        self.leftBorderView.borderColor = GCViewConfig.colorForRoundedBorder()
        
        self.borderView.setNeedsDisplay()
        self.leftBorderView.setNeedsDisplay()
        
        if let icon = activity.icon(){
            self.iconView.image = icon
        }else{
            self.iconView.image = nil;
        }
        
        if let durationField = GCField(for: gcFieldFlag.sumDuration, andActivityType: activity.activityType),
           let duration = activity.numberWithUnit(for: durationField){
            self.leftFieldValues.add(field: durationField, numberWithUnit: duration)
        }
        if let distanceField = GCField(for: gcFieldFlag.sumDistance, andActivityType: activity.activityType),
           let distance = activity.numberWithUnit(for: distanceField ){
            self.leftFieldValues.add(field: distanceField, numberWithUnit: distance)
        }
        
        self.leftFieldValues.valueAttribute = GCViewConfig.attribute(rzAttribute.title)
        self.leftFieldValues.unitAttribute = GCViewConfig.attribute(rzAttribute.title)
        self.leftFieldValues.displayIcons = .hide
        self.leftFieldValues.defaultVerticalSpacing = 10.0
        self.leftFieldValues.geometry.timeAlignment = .center
        self.leftFieldValues.geometry.alignment = .center
        self.leftFieldValues.distributeVertically = true;
        
        self.rightFieldValues.geometry.unitAlignment = .left
        self.rightFieldValues.geometry.numberAlignment = .right
        self.rightFieldValues.displayIcons = .left
        self.rightFieldValues.iconColor = UIColor.darkGray
        self.rightFieldValues.defaultVerticalSpacing = 2.0
        self.rightFieldValues.valueAttribute = GCViewConfig.attribute(rzAttribute.secondaryValue)
        self.rightFieldValues.unitAttribute = GCViewConfig.attribute(rzAttribute.secondaryUnit)
        self.rightFieldValues.distributeVertically = false

        let rightFields : [GCField] = [
            GCField(for: gcFieldFlag.weightedMeanSpeed, andActivityType: activity.activityType),
            GCField(for: gcFieldFlag.weightedMeanHeartRate, andActivityType: activity.activityType),
            GCField(for: gcFieldFlag.power, andActivityType: activity.activityType),
            GCField(for: gcFieldFlag.altitudeMeters, andActivityType: activity.activityType),
        ]
        for field in rightFields {
            if let nu = activity.numberWithUnit(for: field) {
                if nu.value != 0.0 {
                    self.rightFieldValues.add(field: field, numberWithUnit: nu)
                }
            }
        }
        let useDate = (activity.date as NSDate)
        self.today.text = useDate.dayFormat()
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        self.date.text = formatter.string(from: activity.date)
        self.time.text = useDate.timeShortFormat()
        self.year.text = String(useDate.calendarUnitFormat(NSCalendar.Unit.year).suffix(2))
        
        self.bottomLabel.attributedText = NSAttributedString(string: activity.displayName,
                                                             attributes: GCViewConfig.attribute(rzAttribute.descriptionField))
    }
}

@objc class GCCellActivityModern: UITableViewCell {
    @objc static let reuseIdentifier = "GCCellActivityModern"
    @objc static let defaultHeight: CGFloat = 144.0

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private let cardView = UIView()
    private let iconBadge = UIView()
    private let iconImageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let typePill = UILabel()
    private let divider = UIView()

    private let distCaption = UILabel()
    private let distValue = UILabel()
    private let durCaption = UILabel()
    private let durValue = UILabel()
    private let paceCaption = UILabel()
    private let paceValue = UILabel()
    private let secondaryLabel = UILabel()

    private let cardBgColor = UIColor(red: 0x18/255.0, green: 0x1B/255.0, blue: 0x24/255.0, alpha: 1.0)
    private let cardHighlightColor = UIColor(red: 0x22/255.0, green: 0x27/255.0, blue: 0x36/255.0, alpha: 1.0)
    private let iconBgColor = UIColor(red: 0x22/255.0, green: 0x26/255.0, blue: 0x34/255.0, alpha: 1.0)
    private let primaryTextColor = UIColor(red: 0xF5/255.0, green: 0xF7/255.0, blue: 0xFA/255.0, alpha: 1.0)
    private let mutedTextColor = UIColor(red: 0x8E/255.0, green: 0x95/255.0, blue: 0xA9/255.0, alpha: 1.0)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupHierarchy()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupHierarchy()
    }

    private func setupHierarchy() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = cardBgColor
        cardView.layer.cornerRadius = 18
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = UIColor(white: 1.0, alpha: 0.08).cgColor
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)

        iconBadge.backgroundColor = iconBgColor
        iconBadge.layer.cornerRadius = 11
        iconBadge.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(iconBadge)

        iconImageView.contentMode = .scaleAspectFit
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconBadge.addSubview(iconImageView)

        titleLabel.font = .systemFont(ofSize: 14.5, weight: .semibold)
        titleLabel.textColor = primaryTextColor
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(titleLabel)

        subtitleLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        subtitleLabel.textColor = mutedTextColor
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(subtitleLabel)

        typePill.font = .systemFont(ofSize: 10.5, weight: .semibold)
        typePill.textAlignment = .center
        typePill.layer.cornerRadius = 10
        typePill.clipsToBounds = true
        typePill.translatesAutoresizingMaskIntoConstraints = false
        typePill.setContentHuggingPriority(.required, for: .horizontal)
        typePill.setContentCompressionResistancePriority(.required, for: .horizontal)
        cardView.addSubview(typePill)

        divider.backgroundColor = UIColor(white: 1.0, alpha: 0.07)
        divider.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(divider)

        let metricsStack = UIStackView(arrangedSubviews: [
            makeMetricColumn(caption: distCaption, title: "DISTANCE", value: distValue),
            makeMetricColumn(caption: durCaption, title: "DURÉE", value: durValue),
            makeMetricColumn(caption: paceCaption, title: "ALLURE", value: paceValue)
        ])
        metricsStack.axis = .horizontal
        metricsStack.distribution = .fillEqually
        metricsStack.spacing = 8
        metricsStack.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(metricsStack)

        secondaryLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        secondaryLabel.textColor = mutedTextColor
        secondaryLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(secondaryLabel)

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -5),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            iconBadge.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 12),
            iconBadge.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 12),
            iconBadge.widthAnchor.constraint(equalToConstant: 36),
            iconBadge.heightAnchor.constraint(equalToConstant: 36),

            iconImageView.centerXAnchor.constraint(equalTo: iconBadge.centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: iconBadge.centerYAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 20),
            iconImageView.heightAnchor.constraint(equalToConstant: 20),

            typePill.centerYAnchor.constraint(equalTo: iconBadge.centerYAnchor),
            typePill.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),
            typePill.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.topAnchor.constraint(equalTo: iconBadge.topAnchor, constant: 0),
            titleLabel.leadingAnchor.constraint(equalTo: iconBadge.trailingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: typePill.leadingAnchor, constant: -8),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: typePill.leadingAnchor, constant: -8),

            divider.topAnchor.constraint(equalTo: iconBadge.bottomAnchor, constant: 10),
            divider.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 12),
            divider.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),
            divider.heightAnchor.constraint(equalToConstant: 1),

            metricsStack.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 9),
            metricsStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 12),
            metricsStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),

            secondaryLabel.topAnchor.constraint(equalTo: metricsStack.bottomAnchor, constant: 6),
            secondaryLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 12),
            secondaryLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),
        ])
    }

    private func makeMetricColumn(caption: UILabel, title: String, value: UILabel) -> UIStackView {
        caption.text = title
        caption.font = .systemFont(ofSize: 9.5, weight: .semibold)
        caption.textColor = mutedTextColor

        value.font = .monospacedDigitSystemFont(ofSize: 15.5, weight: .bold)
        value.textColor = primaryTextColor
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.8

        let stack = UIStackView(arrangedSubviews: [caption, value])
        stack.axis = .vertical
        stack.spacing = 2
        return stack
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        cardView.backgroundColor = highlighted ? cardHighlightColor : cardBgColor
    }

    private func sportSymbolName(for activityType: String) -> String {
        return GCActivityListHeaderView.sportSymbolName(for: activityType)
    }

    @objc func setup(for activity: GCActivity) {
        let accentColor = GCViewConfig.textColor(forActivity: activity) ?? UIColor(red: 0xE2/255.0, green: 0xFA/255.0, blue: 0x48/255.0, alpha: 1.0)

        let symConfig = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        iconImageView.image = UIImage(systemName: sportSymbolName(for: activity.activityType), withConfiguration: symConfig)
        iconImageView.tintColor = accentColor

        let name = activity.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        titleLabel.text = name.isEmpty ? activity.activityTypeDetail.displayName() : name

        let dateStr = Self.dateFormatter.string(from: activity.date).capitalized
        let timeStr = Self.timeFormatter.string(from: activity.date)
        subtitleLabel.text = "\(dateStr) · \(timeStr)"

        let badgeTitle = activity.activityTypeDetail.displayName()
        typePill.text = "  \(badgeTitle)  "
        typePill.textColor = accentColor
        typePill.backgroundColor = accentColor.withAlphaComponent(0.14)

        // Primary metrics
        if let distField = GCField(for: gcFieldFlag.sumDistance, andActivityType: activity.activityType),
           let dist = activity.numberWithUnit(for: distField), dist.value > 0 {
            distValue.text = dist.description
        } else {
            distValue.text = "—"
        }

        if let durField = GCField(for: gcFieldFlag.sumDuration, andActivityType: activity.activityType),
           let dur = activity.numberWithUnit(for: durField), dur.value > 0 {
            durValue.text = dur.description
        } else {
            durValue.text = "—"
        }

        if let speedField = GCField(for: gcFieldFlag.weightedMeanSpeed, andActivityType: activity.activityType),
           let speed = activity.numberWithUnit(for: speedField), speed.value > 0 {
            paceValue.text = speed.description
            paceValue.textColor = accentColor
            paceCaption.text = activity.activityType == GC_TYPE_CYCLING ? "VITESSE" : "ALLURE"
        } else {
            paceValue.text = "—"
            paceValue.textColor = mutedTextColor
        }

        // Secondary compact strip
        var parts: [String] = []
        if let hrField = GCField(for: gcFieldFlag.weightedMeanHeartRate, andActivityType: activity.activityType),
           let hr = activity.numberWithUnit(for: hrField), hr.value > 0 {
            parts.append("FC \(hr.description)")
        }
        if let elevField = GCField(for: gcFieldFlag.altitudeMeters, andActivityType: activity.activityType),
           let elev = activity.numberWithUnit(for: elevField), elev.value > 0 {
            parts.append("D+ \(elev.description)")
        }
        if let pwrField = GCField(for: gcFieldFlag.power, andActivityType: activity.activityType),
           let pwr = activity.numberWithUnit(for: pwrField), pwr.value > 0 {
            parts.append("Puiss. \(pwr.description)")
        }
        secondaryLabel.text = parts.isEmpty ? " " : parts.joined(separator: "   ·   ")
    }
}

// MARK: - Volt & Cobalt Activity List Header (Icon Filter Bar + Weekly Volt Summary Card)

@objc class GCActivityListHeaderView: UIView {

    @objc static let preferredHeight: CGFloat = 132.0

    @objc var onSelectActivityType: ((String?) -> Void)?
    @objc var onTapWeeklySummary: (() -> Void)?

    private let filterScrollView = UIScrollView()
    private let filterStackView = UIStackView()

    private let summaryCard = UIButton(type: .custom)
    private let summaryKickerLabel = UILabel()
    private let summaryMainLabel = UILabel()
    private let arrowCircle = UIView()
    private let arrowImageView = UIImageView()

    private var currentSelectedType: String? = nil
    private var orderedTypes: [String] = []
    private var chipButtons: [(type: String?, button: UIButton)] = []

    // Palette Volt & Cobalt
    private let voltColor = UIColor(red: 0xE2/255.0, green: 0xFA/255.0, blue: 0x48/255.0, alpha: 1.0)
    private let voltHighlightColor = UIColor(red: 0xD2/255.0, green: 0xEB/255.0, blue: 0x38/255.0, alpha: 1.0)
    private let inkDarkColor = UIColor(red: 0x0E/255.0, green: 0x10/255.0, blue: 0x15/255.0, alpha: 1.0)
    private let oliveKickerColor = UIColor(red: 0x32/255.0, green: 0x3A/255.0, blue: 0x10/255.0, alpha: 1.0)
    private let oliveSubColor = UIColor(red: 0x26/255.0, green: 0x2D/255.0, blue: 0x0A/255.0, alpha: 1.0)
    private let chipBgColor = UIColor(red: 0x18/255.0, green: 0x1B/255.0, blue: 0x24/255.0, alpha: 1.0)
    private let chipBorderColor = UIColor(red: 0x2B/255.0, green: 0x31/255.0, blue: 0x42/255.0, alpha: 1.0)
    private let chipSelectedBgColor = UIColor(red: 0xF3/255.0, green: 0xEF/255.0, blue: 0xE2/255.0, alpha: 1.0)
    private let chipIconMutedColor = UIColor(red: 0xC6/255.0, green: 0xCE/255.0, blue: 0xDF/255.0, alpha: 1.0)

    static func sportSymbolName(for activityType: String) -> String {
        switch activityType {
        case GC_TYPE_RUNNING:    return "figure.run"
        case GC_TYPE_CYCLING:    return "bicycle"
        case GC_TYPE_SWIMMING:   return "figure.pool.swim"
        case GC_TYPE_HIKING:     return "figure.hiking"
        case GC_TYPE_WALKING:    return "figure.walk"
        case GC_TYPE_FITNESS:    return "dumbbell.fill"
        case GC_TYPE_TENNIS:     return "tennis.racket"
        case GC_TYPE_SKI_DOWN, GC_TYPE_SKI_BACK: return "figure.skiing.downhill"
        case GC_TYPE_SKI_XC:     return "figure.skiing.crosscountry"
        case GC_TYPE_MULTISPORT: return "figure.mixed.cardio"
        case GC_TYPE_TRANSITION: return "arrow.left.arrow.right"
        case GC_TYPE_OTHER:      return "bolt.heart.fill"
        default:                 return "figure.mixed.cardio"
        }
    }

    private static func frenchLabel(for activityType: String) -> String {
        switch activityType {
        case GC_TYPE_RUNNING:    return "COURSE"
        case GC_TYPE_CYCLING:    return "VÉLO"
        case GC_TYPE_SWIMMING:   return "NATATION"
        case GC_TYPE_HIKING:     return "RANDO"
        case GC_TYPE_WALKING:    return "MARCHE"
        case GC_TYPE_FITNESS:    return "FITNESS"
        case GC_TYPE_TENNIS:     return "TENNIS"
        case GC_TYPE_SKI_DOWN, GC_TYPE_SKI_BACK, GC_TYPE_SKI_XC: return "SKI"
        case GC_TYPE_MULTISPORT: return "MULTISPORT"
        default:                 return activityType.uppercased()
        }
    }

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

        // 1. Horizontal scrollable icon filter bar
        filterScrollView.showsHorizontalScrollIndicator = false
        filterScrollView.alwaysBounceHorizontal = true
        filterScrollView.contentInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        filterScrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(filterScrollView)

        filterStackView.axis = .horizontal
        filterStackView.alignment = .center
        filterStackView.spacing = 8
        filterStackView.translatesAutoresizingMaskIntoConstraints = false
        filterScrollView.addSubview(filterStackView)

        // 2. Compact 2-line Weekly Volt summary card
        summaryCard.backgroundColor = voltColor
        summaryCard.layer.cornerRadius = 18
        summaryCard.layer.cornerCurve = .continuous
        summaryCard.translatesAutoresizingMaskIntoConstraints = false
        summaryCard.addTarget(self, action: #selector(handleSummaryTap), for: .touchUpInside)
        summaryCard.addTarget(self, action: #selector(handleSummaryTouchDown), for: .touchDown)
        summaryCard.addTarget(self, action: #selector(handleSummaryTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        addSubview(summaryCard)

        summaryKickerLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        summaryKickerLabel.textColor = oliveKickerColor
        summaryKickerLabel.adjustsFontSizeToFitWidth = true
        summaryKickerLabel.minimumScaleFactor = 0.85
        summaryKickerLabel.isUserInteractionEnabled = false
        summaryKickerLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryCard.addSubview(summaryKickerLabel)

        summaryMainLabel.font = .monospacedDigitSystemFont(ofSize: 21, weight: .bold)
        summaryMainLabel.textColor = inkDarkColor
        summaryMainLabel.adjustsFontSizeToFitWidth = true
        summaryMainLabel.minimumScaleFactor = 0.78
        summaryMainLabel.isUserInteractionEnabled = false
        summaryMainLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryCard.addSubview(summaryMainLabel)

        arrowCircle.backgroundColor = inkDarkColor.withAlphaComponent(0.11)
        arrowCircle.layer.cornerRadius = 18
        arrowCircle.isUserInteractionEnabled = false
        arrowCircle.translatesAutoresizingMaskIntoConstraints = false
        summaryCard.addSubview(arrowCircle)

        let arrowConfig = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        arrowImageView.image = UIImage(systemName: "arrow.right", withConfiguration: arrowConfig)
        arrowImageView.tintColor = inkDarkColor
        arrowImageView.contentMode = .scaleAspectFit
        arrowImageView.isUserInteractionEnabled = false
        arrowImageView.translatesAutoresizingMaskIntoConstraints = false
        arrowCircle.addSubview(arrowImageView)

        NSLayoutConstraint.activate([
            filterScrollView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            filterScrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            filterScrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            filterScrollView.heightAnchor.constraint(equalToConstant: 38),

            filterStackView.topAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.topAnchor),
            filterStackView.bottomAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.bottomAnchor),
            filterStackView.leadingAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.leadingAnchor),
            filterStackView.trailingAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.trailingAnchor),
            filterStackView.heightAnchor.constraint(equalTo: filterScrollView.frameLayoutGuide.heightAnchor),

            summaryCard.topAnchor.constraint(equalTo: filterScrollView.bottomAnchor, constant: 8),
            summaryCard.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            summaryCard.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            summaryCard.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            arrowCircle.centerYAnchor.constraint(equalTo: summaryCard.centerYAnchor),
            arrowCircle.trailingAnchor.constraint(equalTo: summaryCard.trailingAnchor, constant: -14),
            arrowCircle.widthAnchor.constraint(equalToConstant: 36),
            arrowCircle.heightAnchor.constraint(equalToConstant: 36),

            arrowImageView.centerXAnchor.constraint(equalTo: arrowCircle.centerXAnchor),
            arrowImageView.centerYAnchor.constraint(equalTo: arrowCircle.centerYAnchor),

            summaryKickerLabel.topAnchor.constraint(equalTo: summaryCard.topAnchor, constant: 13),
            summaryKickerLabel.leadingAnchor.constraint(equalTo: summaryCard.leadingAnchor, constant: 16),
            summaryKickerLabel.trailingAnchor.constraint(lessThanOrEqualTo: arrowCircle.leadingAnchor, constant: -10),

            summaryMainLabel.topAnchor.constraint(equalTo: summaryKickerLabel.bottomAnchor, constant: 3),
            summaryMainLabel.leadingAnchor.constraint(equalTo: summaryKickerLabel.leadingAnchor),
            summaryMainLabel.trailingAnchor.constraint(lessThanOrEqualTo: arrowCircle.leadingAnchor, constant: -10),
        ])
    }

    @objc func update(with organizer: GCActivitiesOrganizer, selectedActivityType: String?) {
        self.currentSelectedType = selectedActivityType

        // 1. Build ordered list of sport types by frequency (excluding GC_TYPE_DAY)
        var counts: [String: Int] = [:]
        for act in organizer.activities {
            let t = act.activityType
            if t == GC_TYPE_DAY { continue }
            counts[t, default: 0] += 1
        }
        let sortedTypes = counts.keys.sorted { (a, b) -> Bool in
            let ca = counts[a] ?? 0
            let cb = counts[b] ?? 0
            if ca != cb { return ca > cb }
            return a < b
        }

        if sortedTypes != self.orderedTypes || self.chipButtons.isEmpty {
            self.orderedTypes = sortedTypes
            rebuildFilterChips()
        } else {
            updateChipStyles()
        }

        // 2. Compute weekly summary on matching activities
        let matchingActivities: [GCActivity]
        if let selected = selectedActivityType {
            matchingActivities = organizer.activities.filter { $0.activityType == selected }
        } else {
            matchingActivities = organizer.activities.filter { $0.activityType != GC_TYPE_DAY }
        }

        let now = Date()
        let weekSeconds: TimeInterval = 7 * 24 * 3600
        var windowActivities = matchingActivities.filter { now.timeIntervalSince($0.date) <= weekSeconds && now.timeIntervalSince($0.date) >= -3600 }
        var isCurrentWeek = true

        // Fallback for historical/demo databases: use the 7-day window ending on the most recent activity
        if windowActivities.isEmpty, let latestDate = matchingActivities.first?.date {
            isCurrentWeek = false
            windowActivities = matchingActivities.filter {
                let delta = latestDate.timeIntervalSince($0.date)
                return delta >= 0 && delta <= weekSeconds
            }
        }

        var totalDistMeters: Double = 0
        var totalDurationSec: Double = 0
        var totalElevMeters: Double = 0

        for act in windowActivities {
            let d = act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDistance)
            if d > 0 { totalDistMeters += d }
            let dur = act.summaryFieldValue(inStoreUnit: gcFieldFlag.sumDuration)
            if dur > 0 { totalDurationSec += dur }
            let elev = act.summaryFieldValue(inStoreUnit: gcFieldFlag.altitudeMeters)
            if elev > 0 { totalElevMeters += elev }
        }

        let count = windowActivities.count
        let sessionWord = count <= 1 ? "SÉANCE" : "SÉANCES"
        var kickerParts: [String] = [isCurrentWeek ? "CETTE SEMAINE" : "7 DERNIERS JOURS"]
        if let selected = selectedActivityType {
            kickerParts.append(Self.frenchLabel(for: selected))
        }
        kickerParts.append("\(count) \(sessionWord)")
        if totalElevMeters >= 10 {
            kickerParts.append("+\(Int(totalElevMeters.rounded())) m D+")
        }
        summaryKickerLabel.text = kickerParts.joined(separator: " · ")

        let distKm = totalDistMeters / 1000.0
        let durationStr = Self.formatDuration(totalDurationSec)
        if distKm >= 0.1 {
            let distStr = String(format: "%.1f km", distKm).replacingOccurrences(of: ".", with: ",")
            summaryMainLabel.text = "\(distStr) · \(durationStr)"
        } else if totalDurationSec > 0 {
            summaryMainLabel.text = durationStr
        } else {
            summaryMainLabel.text = "Aucune séance"
        }
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let totalMinutes = Int((seconds / 60.0).rounded())
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 {
            return String(format: "%dh %02dm", hours, mins)
        } else {
            return "\(mins) min"
        }
    }

    private func rebuildFilterChips() {
        for sub in filterStackView.arrangedSubviews {
            filterStackView.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        chipButtons.removeAll()

        // "Toutes" pill
        let allButton = makeChipButton(title: "Toutes", symbolName: nil, activityType: nil, tagIndex: 0)
        filterStackView.addArrangedSubview(allButton)
        chipButtons.append((type: nil, button: allButton))

        // Icon-only sport chips
        for (idx, type) in orderedTypes.enumerated() {
            let sym = Self.sportSymbolName(for: type)
            let btn = makeChipButton(title: nil, symbolName: sym, activityType: type, tagIndex: idx + 1)
            btn.accessibilityLabel = Self.frenchLabel(for: type).capitalized
            filterStackView.addArrangedSubview(btn)
            chipButtons.append((type: type, button: btn))
        }

        updateChipStyles()
    }

    private func makeChipButton(title: String?, symbolName: String?, activityType: String?, tagIndex: Int) -> UIButton {
        let btn = UIButton(type: .system)
        btn.tag = tagIndex
        btn.layer.cornerRadius = 18
        btn.layer.cornerCurve = .continuous
        btn.layer.borderWidth = 1
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.addTarget(self, action: #selector(handleChipTap(_:)), for: .touchUpInside)

        if let title = title {
            btn.setTitle(title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
            NSLayoutConstraint.activate([
                btn.heightAnchor.constraint(equalToConstant: 36)
            ])
        } else if let symbolName = symbolName {
            let cfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            btn.setImage(UIImage(systemName: symbolName, withConfiguration: cfg), for: .normal)
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 46),
                btn.heightAnchor.constraint(equalToConstant: 36)
            ])
        }
        return btn
    }

    private func updateChipStyles() {
        for item in chipButtons {
            let isSelected = (item.type == currentSelectedType)
            let btn = item.button
            if isSelected {
                btn.backgroundColor = chipSelectedBgColor
                btn.layer.borderColor = chipSelectedBgColor.cgColor
                btn.tintColor = inkDarkColor
                btn.setTitleColor(inkDarkColor, for: .normal)
            } else {
                btn.backgroundColor = chipBgColor
                btn.layer.borderColor = chipBorderColor.cgColor
                btn.tintColor = chipIconMutedColor
                btn.setTitleColor(chipIconMutedColor, for: .normal)
            }
        }
    }

    @objc private func handleChipTap(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < chipButtons.count else { return }
        let tappedType = chipButtons[idx].type
        // Tapping an already-active sport chip returns to "Toutes"
        let nextType: String? = (tappedType != nil && tappedType == currentSelectedType) ? nil : tappedType
        currentSelectedType = nextType
        updateChipStyles()
        onSelectActivityType?(nextType)
    }

    @objc private func handleSummaryTouchDown() {
        UIView.animate(withDuration: 0.12) {
            self.summaryCard.backgroundColor = self.voltHighlightColor
            self.summaryCard.transform = CGAffineTransform(scaleX: 0.985, y: 0.985)
        }
    }

    @objc private func handleSummaryTouchUp() {
        UIView.animate(withDuration: 0.18) {
            self.summaryCard.backgroundColor = self.voltColor
            self.summaryCard.transform = .identity
        }
    }

    @objc private func handleSummaryTap() {
        onTapWeeklySummary?()
    }
}
