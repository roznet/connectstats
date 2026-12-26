//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import SwiftUI

/// Notices that have to come with what the app uses: the drawing of the body, and the sources of the
/// table of exercise muscles that ask for it.
struct LicencesScreen: View {
    static var notices: [String] { BodyFigure.licences + MuscleTable.shared.notices }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                ForEach(LicencesScreen.notices, id: \.self) { notice in
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            .padding(Theme.Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.Color.background)
        .accessibilityIdentifier("licencesScreen")
    }
}
