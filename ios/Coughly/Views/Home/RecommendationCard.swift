import SwiftUI

/// Kartu rekomendasi di Home, isinya mengikuti status malam terakhir.
struct RecommendationCard: View {
    let status: WeeklyCoughStats.Status

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title)
                .foregroundStyle(tint)
                .frame(width: 44)

            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch status {
        case .empty                                : return "Recommendation"
        case .healthy                              : return "Your cough looks healthy"
        case .frequentCoughing, .mostlySymptomatic : return "Consider talking to your doctor"
        }
    }

    private var message: String {
        switch status {
        case .empty             : return "Begin monitoring to give you the best recommendation."
        case .healthy           : return "Your cough activity appears to be within a healthy range."
        case .frequentCoughing  : return "Your cough frequency may be worth discussing with a doctor."
        case .mostlySymptomatic : return "Most of your coughs last night sounded symptomatic. It may be worth discussing with a doctor."
        }
    }

    private var icon: String {
        switch status {
        case .empty                                : return "sparkles"
        case .healthy                              : return "checkmark.seal.fill"
        case .frequentCoughing, .mostlySymptomatic : return "list.clipboard.fill"
        }
    }

    private var tint: Color {
        switch status {
        case .empty                                : return .blue
        case .healthy                              : return .green
        case .frequentCoughing, .mostlySymptomatic : return .orange
        }
    }
}
