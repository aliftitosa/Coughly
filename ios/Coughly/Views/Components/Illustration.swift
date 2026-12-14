import SwiftUI
import UIKit

/// Gambar ilustrasi dari Assets. Kalau asset belum ditambahkan,
/// tampilkan SF Symbol sebagai placeholder supaya layout tetap jalan.
struct Illustration: View {
    let assetName          : String
    let fallbackSystemName : String

    var body: some View {
        if UIImage(named: assetName) != nil {
            Image(assetName)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: fallbackSystemName)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
                .padding(40)
                .frame(maxWidth: .infinity)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 24))
                .accessibilityHidden(true)
        }
    }
}
