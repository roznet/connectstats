//  MIT License
//
//  Created on 26/11/2020 for ConnectStats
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



import Foundation
import RZUtilsTouch

extension GCActivityDetailViewController {
    
    @objc func tableView(_ tableView: UITableView, fieldCellForRowAtIndexPath indexPath: IndexPath) -> UITableViewCell {
        guard let cell = GCCellGrid(tableView) else { return UITableViewCell(frame: CGRect.zero)}
        
        if let organizedFields = self.organizedFields {
            var fieldIndex = indexPath.row
            let isWide = self.isWide
            if isWide {
                fieldIndex *= 2
            }
            
            if fieldIndex < organizedFields.groupedPrimaryFields.count {
                let fields = organizedFields.groupedPrimaryFields[ fieldIndex ]
                var second : [GCField] = []
                if isWide && fieldIndex + 1 < organizedFields.groupedPrimaryFields.count {
                    second = organizedFields.groupedPrimaryFields[ fieldIndex + 1]
                }
                cell.setupActivityDetail(fields: fields, activity: self.activity, geometry: self.organizedFields.geometry, second: second)
                if indexPath.row % 2 == 0 {
                    if let color = GCViewConfig.defaultColor(gcSkinDefaultColor.backgroundEven) {
                        cell.setupBackgroundColors([color])
                    }
                }else{
                    if let color = GCViewConfig.defaultColor(gcSkinDefaultColor.backgroundOdd) {
                        cell.setupBackgroundColors([color])
                    }
                }
            }
        
        }
        return cell
    }
}

// MARK: - Volt & Cobalt Activity Detail Modern Cells

private enum GCDetailModernPalette {
    static let cardBg = UIColor(red: 0x18/255.0, green: 0x1B/255.0, blue: 0x24/255.0, alpha: 1.0)
    static let cardHighlight = UIColor(red: 0x21/255.0, green: 0x26/255.0, blue: 0x34/255.0, alpha: 1.0)
    static let innerTileBg = UIColor(red: 0x11/255.0, green: 0x14/255.0, blue: 0x1C/255.0, alpha: 1.0)
    static let cardBorder = UIColor(red: 0x25/255.0, green: 0x2A/255.0, blue: 0x38/255.0, alpha: 1.0)
    static let badgeBg = UIColor(red: 0x22/255.0, green: 0x26/255.0, blue: 0x34/255.0, alpha: 1.0)
    static let primaryText = UIColor(red: 0xF4/255.0, green: 0xF6/255.0, blue: 0xFA/255.0, alpha: 1.0)
    static let secondaryText = UIColor(red: 0x9B/255.0, green: 0xA4/255.0, blue: 0xB8/255.0, alpha: 1.0)
    static let mutedText = UIColor(red: 0x7A/255.0, green: 0x84/255.0, blue: 0x9A/255.0, alpha: 1.0)
    static let volt = UIColor(red: 0xE2/255.0, green: 0xFA/255.0, blue: 0x48/255.0, alpha: 1.0)
    static let cobalt = UIColor(red: 0x5B/255.0, green: 0x8C/255.0, blue: 0xFF/255.0, alpha: 1.0)
    static let cyan = UIColor(red: 0x38/255.0, green: 0xD9/255.0, blue: 0xF5/255.0, alpha: 1.0)
    static let inkDark = UIColor(red: 0x0E/255.0, green: 0x10/255.0, blue: 0x15/255.0, alpha: 1.0)

    static func tintedBackground(for activityType: String?) -> UIColor {
        switch activityType {
        case GC_TYPE_RUNNING:  return UIColor(red: 0x13/255.0, green: 0x16/255.0, blue: 0x0E/255.0, alpha: 1.0)
        case GC_TYPE_CYCLING:  return UIColor(red: 0x0E/255.0, green: 0x12/255.0, blue: 0x1E/255.0, alpha: 1.0)
        case GC_TYPE_SWIMMING: return UIColor(red: 0x0C/255.0, green: 0x15/255.0, blue: 0x1B/255.0, alpha: 1.0)
        case GC_TYPE_HIKING:   return UIColor(red: 0x18/255.0, green: 0x12/255.0, blue: 0x0F/255.0, alpha: 1.0)
        default:               return UIColor(red: 0x0E/255.0, green: 0x10/255.0, blue: 0x15/255.0, alpha: 1.0)
        }
    }

    static func heroInkColor(on background: UIColor) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        background.getRed(&r, green: &g, blue: &b, alpha: &a)
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return luminance > 0.56 ? inkDark : .white
    }
}

@objc extension GCDetailHeaderCellModern {
    @objc static func tintedBackground(for activity: GCActivity?) -> UIColor {
        return GCDetailModernPalette.tintedBackground(for: activity?.activityType)
    }
}

@objc class GCDetailHeaderCellModern: UITableViewCell {
    @objc static let reuseIdentifier = "GCDetailHeaderCellModern"
    @objc static let defaultHeight: CGFloat = 204.0

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale.current
        df.dateFormat = "EEEE d MMM yyyy · HH:mm"
        return df
    }()

    private let cardView = UIView()
    private let iconBadge = UIView()
    private let iconImageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let sportPill = UILabel()

    private let kpi1Caption = UILabel()
    private let kpi1Value = UILabel()
    private let kpi2Caption = UILabel()
    private let kpi2Value = UILabel()
    private let kpi3Caption = UILabel()
    private let kpi3Value = UILabel()
    private let kpi4Caption = UILabel()
    private let kpi4Value = UILabel()
    private var kpiTiles: [UIView] = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = GCDetailModernPalette.cardBg
        cardView.layer.cornerRadius = 20
        cardView.layer.cornerCurve = .continuous
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = GCDetailModernPalette.cardBorder.cgColor
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)

        iconBadge.backgroundColor = GCDetailModernPalette.badgeBg
        iconBadge.layer.cornerRadius = 12
        iconBadge.layer.cornerCurve = .continuous
        iconBadge.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(iconBadge)

        iconImageView.contentMode = .scaleAspectFit
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconBadge.addSubview(iconImageView)

        titleLabel.font = .systemFont(ofSize: 17.5, weight: .bold)
        titleLabel.textColor = GCDetailModernPalette.primaryText
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(titleLabel)

        subtitleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        subtitleLabel.textColor = GCDetailModernPalette.secondaryText
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(subtitleLabel)

        sportPill.font = .systemFont(ofSize: 10.5, weight: .bold)
        sportPill.textAlignment = .center
        sportPill.layer.cornerRadius = 10
        sportPill.layer.cornerCurve = .continuous
        sportPill.clipsToBounds = true
        sportPill.setContentHuggingPriority(.required, for: .horizontal)
        sportPill.setContentCompressionResistancePriority(.required, for: .horizontal)
        sportPill.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(sportPill)

        let t1 = makeKpiTile(caption: kpi1Caption, value: kpi1Value)
        let t2 = makeKpiTile(caption: kpi2Caption, value: kpi2Value)
        let t3 = makeKpiTile(caption: kpi3Caption, value: kpi3Value)
        let t4 = makeKpiTile(caption: kpi4Caption, value: kpi4Value)
        kpiTiles = [t1, t2, t3, t4]

        let row1 = UIStackView(arrangedSubviews: [t1, t2])
        row1.axis = .horizontal
        row1.distribution = .fillEqually
        row1.spacing = 8

        let row2 = UIStackView(arrangedSubviews: [t3, t4])
        row2.axis = .horizontal
        row2.distribution = .fillEqually
        row2.spacing = 8

        let grid = UIStackView(arrangedSubviews: [row1, row2])
        grid.axis = .vertical
        grid.distribution = .fillEqually
        grid.spacing = 8
        grid.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(grid)

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            iconBadge.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 14),
            iconBadge.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 14),
            iconBadge.widthAnchor.constraint(equalToConstant: 40),
            iconBadge.heightAnchor.constraint(equalToConstant: 40),

            iconImageView.centerXAnchor.constraint(equalTo: iconBadge.centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: iconBadge.centerYAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 22),
            iconImageView.heightAnchor.constraint(equalToConstant: 22),

            sportPill.centerYAnchor.constraint(equalTo: iconBadge.centerYAnchor),
            sportPill.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),
            sportPill.heightAnchor.constraint(equalToConstant: 22),

            titleLabel.topAnchor.constraint(equalTo: iconBadge.topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: iconBadge.trailingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: sportPill.leadingAnchor, constant: -8),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: sportPill.leadingAnchor, constant: -8),

            grid.topAnchor.constraint(equalTo: iconBadge.bottomAnchor, constant: 12),
            grid.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 14),
            grid.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),
            grid.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -14),
        ])
    }

    private func makeKpiTile(caption: UILabel, value: UILabel) -> UIView {
        let tile = UIView()
        tile.backgroundColor = GCDetailModernPalette.innerTileBg
        tile.layer.cornerRadius = 12
        tile.layer.cornerCurve = .continuous
        tile.translatesAutoresizingMaskIntoConstraints = false

        caption.font = .systemFont(ofSize: 9.5, weight: .semibold)
        caption.textColor = GCDetailModernPalette.mutedText
        caption.translatesAutoresizingMaskIntoConstraints = false

        value.font = .monospacedDigitSystemFont(ofSize: 16.5, weight: .bold)
        value.textColor = GCDetailModernPalette.primaryText
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.78
        value.translatesAutoresizingMaskIntoConstraints = false

        tile.addSubview(caption)
        tile.addSubview(value)

        NSLayoutConstraint.activate([
            caption.topAnchor.constraint(equalTo: tile.topAnchor, constant: 8),
            caption.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 11),
            caption.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -10),

            value.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 2),
            value.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 11),
            value.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -10),
            value.bottomAnchor.constraint(lessThanOrEqualTo: tile.bottomAnchor, constant: -7),
        ])
        return tile
    }

    @objc func setup(for activity: GCActivity?) {
        guard let activity = activity else { return }
        let accent = GCViewConfig.textColor(forActivity: activity) ?? GCDetailModernPalette.volt
        let ink = GCDetailModernPalette.heroInkColor(on: accent)
        let isLightHero = (ink == GCDetailModernPalette.inkDark)
        let tileBg = isLightHero ? ink.withAlphaComponent(0.10) : UIColor.white.withAlphaComponent(0.16)
        let badgeBg = isLightHero ? ink.withAlphaComponent(0.13) : UIColor.white.withAlphaComponent(0.18)
        let captionInk = ink.withAlphaComponent(0.68)

        // Option B: Hero card filled with sport color
        cardView.backgroundColor = accent
        cardView.layer.borderWidth = 0
        iconBadge.backgroundColor = badgeBg
        titleLabel.textColor = ink
        subtitleLabel.textColor = ink.withAlphaComponent(0.74)

        for tile in kpiTiles {
            tile.backgroundColor = tileBg
        }
        for cap in [kpi1Caption, kpi2Caption, kpi3Caption, kpi4Caption] {
            cap.textColor = captionInk
        }
        for val in [kpi1Value, kpi2Value, kpi3Value, kpi4Value] {
            val.textColor = ink
        }

        let symConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        let symName = GCActivityListHeaderView.sportSymbolName(for: activity.activityType)
        iconImageView.image = UIImage(systemName: symName, withConfiguration: symConfig)
        iconImageView.tintColor = ink

        let name = activity.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        titleLabel.text = name.isEmpty ? activity.activityTypeDetail.displayName() : name

        var sub = Self.dateFormatter.string(from: activity.date).capitalized
        let loc = activity.location
        if !loc.isEmpty && loc != name {
            sub += " · \(loc)"
        }
        subtitleLabel.text = sub

        let badge = activity.activityTypeDetail.displayName()
        sportPill.text = "  \(badge)  "
        sportPill.textColor = ink
        sportPill.backgroundColor = badgeBg

        // KPI 1: Distance
        kpi1Caption.text = "DISTANCE"
        if let f = GCField(for: gcFieldFlag.sumDistance, andActivityType: activity.activityType),
           let nu = activity.numberWithUnit(for: f), nu.value > 0 {
            kpi1Value.text = nu.description
        } else {
            kpi1Value.text = "—"
        }

        // KPI 2: Duration
        kpi2Caption.text = "DURÉE"
        if let f = GCField(for: gcFieldFlag.sumDuration, andActivityType: activity.activityType),
           let nu = activity.numberWithUnit(for: f), nu.value > 0 {
            kpi2Value.text = nu.description
        } else {
            kpi2Value.text = "—"
        }

        // KPI 3: Pace / Speed
        kpi3Caption.text = activity.activityType == GC_TYPE_CYCLING ? "VITESSE MOY." : "ALLURE MOY."
        if let f = GCField(for: gcFieldFlag.weightedMeanSpeed, andActivityType: activity.activityType),
           let nu = activity.numberWithUnit(for: f), nu.value > 0 {
            kpi3Value.text = nu.description
        } else {
            kpi3Value.text = "—"
            kpi3Value.textColor = captionInk
        }

        // KPI 4: Heart Rate, fallback to Elevation or Power
        if let f = GCField(for: gcFieldFlag.weightedMeanHeartRate, andActivityType: activity.activityType),
           let nu = activity.numberWithUnit(for: f), nu.value > 0 {
            kpi4Caption.text = "FC MOYENNE"
            kpi4Value.text = nu.description
        } else if let f = GCField(for: gcFieldFlag.altitudeMeters, andActivityType: activity.activityType),
                  let nu = activity.numberWithUnit(for: f), nu.value > 0 {
            kpi4Caption.text = "DÉNIVELÉ +"
            kpi4Value.text = nu.description
        } else if let f = GCField(for: gcFieldFlag.power, andActivityType: activity.activityType),
                  let nu = activity.numberWithUnit(for: f), nu.value > 0 {
            kpi4Caption.text = "PUISSANCE"
            kpi4Value.text = nu.description
        } else {
            kpi4Caption.text = "CALORIES"
            kpi4Value.text = "—"
            kpi4Value.textColor = captionInk
        }
    }
}

@objc class GCDetailMetricCardCellModern: UITableViewCell {
    @objc static let reuseIdentifier = "GCDetailMetricCardCellModern"

    private let cardView = UIView()
    private let nameLabel = UILabel()
    private let secondaryLabel = UILabel()
    private let valueLabel = UILabel()
    private let graphBadge = UIImageView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = GCDetailModernPalette.cardBg
        cardView.layer.cornerRadius = 14
        cardView.layer.cornerCurve = .continuous
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = GCDetailModernPalette.cardBorder.cgColor
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)

        nameLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        nameLabel.textColor = GCDetailModernPalette.primaryText
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(nameLabel)

        secondaryLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        secondaryLabel.textColor = GCDetailModernPalette.secondaryText
        secondaryLabel.lineBreakMode = .byTruncatingTail
        secondaryLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(secondaryLabel)

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 16.5, weight: .bold)
        valueLabel.textColor = GCDetailModernPalette.primaryText
        valueLabel.textAlignment = .right
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(valueLabel)

        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        graphBadge.image = UIImage(systemName: "chart.xyaxis.line", withConfiguration: cfg)
        graphBadge.tintColor = GCDetailModernPalette.cobalt
        graphBadge.contentMode = .scaleAspectFit
        graphBadge.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(graphBadge)

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3.5),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3.5),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            graphBadge.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            graphBadge.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),
            graphBadge.widthAnchor.constraint(equalToConstant: 18),
            graphBadge.heightAnchor.constraint(equalToConstant: 18),

            valueLabel.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            valueLabel.trailingAnchor.constraint(equalTo: graphBadge.leadingAnchor, constant: -8),

            nameLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 11),
            nameLabel.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 14),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: valueLabel.leadingAnchor, constant: -10),

            secondaryLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),
            secondaryLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            secondaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: valueLabel.leadingAnchor, constant: -10),
        ])
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        cardView.backgroundColor = highlighted ? GCDetailModernPalette.cardHighlight : GCDetailModernPalette.cardBg
    }

    @objc func setup(fields: [GCField], activity: GCActivity, hasGraph: Bool) {
        guard let primary = fields.first else { return }
        nameLabel.text = primary.displayName()

        if let nu = activity.numberWithUnit(for: primary) {
            valueLabel.text = nu.description
        } else {
            valueLabel.text = "—"
        }

        let accent = GCViewConfig.textColor(forActivity: activity) ?? GCDetailModernPalette.volt
        valueLabel.textColor = hasGraph ? accent : GCDetailModernPalette.primaryText
        graphBadge.isHidden = !hasGraph

        var secParts: [String] = []
        for field in fields.dropFirst() {
            if let nu = activity.numberWithUnit(for: field) {
                let shortName = field.displayName(withPrimary: primary)
                secParts.append("\(shortName) \(nu.description)")
            }
        }
        secondaryLabel.text = secParts.isEmpty ? " " : secParts.joined(separator: " · ")
    }
}

@objc class GCDetailWeatherCellModern: UITableViewCell {
    @objc static let reuseIdentifier = "GCDetailWeatherCellModern"
    @objc static let defaultHeight: CGFloat = 68.0

    private let cardView = UIView()
    private let iconImageView = UIImageView()
    private let titleLabel = UILabel()
    private let detailsLabel = UILabel()
    private let tempLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = GCDetailModernPalette.cardBg
        cardView.layer.cornerRadius = 14
        cardView.layer.cornerCurve = .continuous
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = GCDetailModernPalette.cardBorder.cgColor
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)

        let cfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        iconImageView.image = UIImage(systemName: "cloud.sun.fill", withConfiguration: cfg)
        iconImageView.tintColor = GCDetailModernPalette.cyan
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(iconImageView)

        titleLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        titleLabel.textColor = GCDetailModernPalette.primaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(titleLabel)

        detailsLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        detailsLabel.textColor = GCDetailModernPalette.secondaryText
        detailsLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(detailsLabel)

        tempLabel.font = .monospacedDigitSystemFont(ofSize: 19, weight: .bold)
        tempLabel.textColor = GCDetailModernPalette.primaryText
        tempLabel.textAlignment = .right
        tempLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(tempLabel)

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            iconImageView.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            iconImageView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 14),
            iconImageView.widthAnchor.constraint(equalToConstant: 26),
            iconImageView.heightAnchor.constraint(equalToConstant: 26),

            tempLabel.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            tempLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),

            titleLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: tempLabel.leadingAnchor, constant: -8),

            detailsLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            detailsLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailsLabel.trailingAnchor.constraint(lessThanOrEqualTo: tempLabel.leadingAnchor, constant: -8),
        ])
    }

    @objc func setup(for activity: GCActivity?) {
        guard let weather = activity?.weather else { return }
        let desc = weather.weatherTypeDesc ?? "Météo"
        titleLabel.text = desc.isEmpty ? "Conditions météo" : desc.capitalized

        if let temp = weather.temperature {
            tempLabel.text = temp.description
        } else {
            tempLabel.text = "—"
        }

        var parts: [String] = []
        if let hum = weather.relativeHumidity {
            parts.append("Humidité \(hum.description)")
        }
        if let wind = weather.windSpeed {
            let dir = weather.windDirectionCompassPoint ?? ""
            parts.append("Vent \(wind.description) \(dir)".trimmingCharacters(in: .whitespaces))
        }
        detailsLabel.text = parts.isEmpty ? "Enregistré lors de la séance" : parts.joined(separator: " · ")

        let lower = desc.lowercased()
        let sym: String
        if lower.contains("rain") || lower.contains("pluie") {
            sym = "cloud.rain.fill"
        } else if lower.contains("snow") || lower.contains("neige") {
            sym = "snowflake"
        } else if lower.contains("sun") || lower.contains("clear") || lower.contains("clair") {
            sym = "sun.max.fill"
        } else {
            sym = "cloud.sun.fill"
        }
        let cfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
        iconImageView.image = UIImage(systemName: sym, withConfiguration: cfg)
    }
}

@objc class GCDetailLapsHeaderCellModern: UITableViewCell {
    @objc static let reuseIdentifier = "GCDetailLapsHeaderCellModern"
    @objc static let defaultHeight: CGFloat = 52.0

    private let titleLabel = UILabel()
    private let pillLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = GCDetailModernPalette.secondaryText
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)

        pillLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        pillLabel.textColor = GCDetailModernPalette.cobalt
        pillLabel.backgroundColor = GCDetailModernPalette.cobalt.withAlphaComponent(0.14)
        pillLabel.layer.cornerRadius = 12
        pillLabel.layer.cornerCurve = .continuous
        pillLabel.clipsToBounds = true
        pillLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pillLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),

            pillLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            pillLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            pillLabel.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    @objc func setup(title: String, detail: String?) {
        titleLabel.text = title.uppercased()
        let actionText = (detail?.isEmpty == false) ? detail! : "Options"
        pillLabel.text = "  \(actionText) ▾  "
    }
}

@objc class GCDetailLapCellModern: UITableViewCell {
    @objc static let reuseIdentifier = "GCDetailLapCellModern"
    @objc static let defaultHeight: CGFloat = 64.0

    private let cardView = UIView()
    private let indexBadge = UILabel()
    private let distDurLabel = UILabel()
    private let barTrack = UIView()
    private let barFill = UIView()
    private var barWidthConstraint: NSLayoutConstraint?
    private let paceLabel = UILabel()
    private let hrLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = GCDetailModernPalette.cardBg
        cardView.layer.cornerRadius = 13
        cardView.layer.cornerCurve = .continuous
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = GCDetailModernPalette.cardBorder.cgColor
        cardView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cardView)

        indexBadge.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .bold)
        indexBadge.textColor = GCDetailModernPalette.primaryText
        indexBadge.backgroundColor = GCDetailModernPalette.badgeBg
        indexBadge.textAlignment = .center
        indexBadge.layer.cornerRadius = 10
        indexBadge.layer.cornerCurve = .continuous
        indexBadge.clipsToBounds = true
        indexBadge.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(indexBadge)

        distDurLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        distDurLabel.textColor = GCDetailModernPalette.primaryText
        distDurLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(distDurLabel)

        barTrack.backgroundColor = GCDetailModernPalette.badgeBg
        barTrack.layer.cornerRadius = 3
        barTrack.clipsToBounds = true
        barTrack.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(barTrack)

        barFill.backgroundColor = GCDetailModernPalette.volt
        barFill.layer.cornerRadius = 3
        barFill.translatesAutoresizingMaskIntoConstraints = false
        barTrack.addSubview(barFill)

        paceLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        paceLabel.textColor = GCDetailModernPalette.volt
        paceLabel.textAlignment = .right
        paceLabel.setContentHuggingPriority(.required, for: .horizontal)
        paceLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(paceLabel)

        hrLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        hrLabel.textColor = GCDetailModernPalette.secondaryText
        hrLabel.textAlignment = .right
        hrLabel.translatesAutoresizingMaskIntoConstraints = false
        cardView.addSubview(hrLabel)

        let wConstraint = barFill.widthAnchor.constraint(equalTo: barTrack.widthAnchor, multiplier: 0.5)
        self.barWidthConstraint = wConstraint

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            indexBadge.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            indexBadge.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 12),
            indexBadge.widthAnchor.constraint(equalToConstant: 30),
            indexBadge.heightAnchor.constraint(equalToConstant: 30),

            paceLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 11),
            paceLabel.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -14),

            hrLabel.topAnchor.constraint(equalTo: paceLabel.bottomAnchor, constant: 2),
            hrLabel.trailingAnchor.constraint(equalTo: paceLabel.trailingAnchor),

            distDurLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 11),
            distDurLabel.leadingAnchor.constraint(equalTo: indexBadge.trailingAnchor, constant: 10),
            distDurLabel.trailingAnchor.constraint(lessThanOrEqualTo: paceLabel.leadingAnchor, constant: -10),

            barTrack.topAnchor.constraint(equalTo: distDurLabel.bottomAnchor, constant: 8),
            barTrack.leadingAnchor.constraint(equalTo: distDurLabel.leadingAnchor),
            barTrack.trailingAnchor.constraint(equalTo: paceLabel.leadingAnchor, constant: -14),
            barTrack.heightAnchor.constraint(equalToConstant: 6),

            barFill.topAnchor.constraint(equalTo: barTrack.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: barTrack.bottomAnchor),
            barFill.leadingAnchor.constraint(equalTo: barTrack.leadingAnchor),
            wConstraint,
        ])
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        cardView.backgroundColor = highlighted ? GCDetailModernPalette.cardHighlight : GCDetailModernPalette.cardBg
    }

    @objc func setup(lapIndex: Int, activity: GCActivity) {
        guard let laps = activity.laps(), lapIndex < laps.count else { return }
        let lap = laps[lapIndex]
        let accent = GCViewConfig.textColor(forActivity: activity) ?? GCDetailModernPalette.volt

        indexBadge.text = "\(lapIndex + 1)"
        indexBadge.textColor = accent
        indexBadge.backgroundColor = accent.withAlphaComponent(0.14)

        // Distance + Duration
        var leftParts: [String] = []
        if lap.distanceMeters > 0 {
            let km = lap.distanceMeters / 1000.0
            if km >= 0.1 {
                leftParts.append(String(format: "%.2f km", km).replacingOccurrences(of: ".", with: ","))
            } else {
                leftParts.append("\(Int(lap.distanceMeters.rounded())) m")
            }
        }
        if lap.elapsed > 0 {
            let secs = Int(lap.elapsed.rounded())
            let mins = secs / 60
            let rem = secs % 60
            leftParts.append(String(format: "%d:%02d", mins, rem))
        }
        distDurLabel.text = leftParts.isEmpty ? "Tour \(lapIndex + 1)" : leftParts.joined(separator: " · ")

        // Speed / Pace
        if lap.speed > 0 {
            let speedNu = GCNumberWithUnit(name: "mps", andValue: lap.speed).convert(to: activity.speedDisplayUnit)
            paceLabel.text = speedNu.description
            paceLabel.textColor = accent
        } else {
            paceLabel.text = "—"
            paceLabel.textColor = GCDetailModernPalette.mutedText
        }

        // Heart rate
        if lap.heartRateBpm > 0 {
            hrLabel.text = "\(Int(lap.heartRateBpm.rounded())) bpm"
        } else {
            hrLabel.text = " "
        }

        // Relative speed bar
        var maxSpeed: Double = 0
        for other in laps {
            if other.speed > maxSpeed { maxSpeed = other.speed }
        }
        let ratio = maxSpeed > 0 ? max(0.15, min(1.0, lap.speed / maxSpeed)) : 0.25
        barFill.backgroundColor = accent
        if let old = barWidthConstraint {
            old.isActive = false
        }
        let newConstraint = barFill.widthAnchor.constraint(equalTo: barTrack.widthAnchor, multiplier: CGFloat(ratio))
        newConstraint.isActive = true
        barWidthConstraint = newConstraint
    }
}
