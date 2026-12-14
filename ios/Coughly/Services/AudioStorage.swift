import Foundation

/// Lokasi penyimpanan file rekaman batuk.
///
/// Path absolut folder app bisa berubah (misalnya setelah install ulang
/// dari Xcode atau update app), jadi yang disimpan di JSON cukup nama
/// file-nya. Path lengkap selalu disusun ulang lewat helper di sini.
enum AudioStorage {

    static let segmentsDirectory: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir  = docs.appendingPathComponent("cough_segments")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func url(forFileName fileName: String) -> URL {
        segmentsDirectory.appendingPathComponent(fileName)
    }
}
