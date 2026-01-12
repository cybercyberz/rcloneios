import Foundation
import SwiftUI

// MARK: - Data Extensions

extension Data {
    var prettyPrintedJSON: String? {
        guard let object = try? JSONSerialization.jsonObject(with: self, options: []),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]),
              let prettyString = String(data: data, encoding: .utf8) else {
            return nil
        }
        return prettyString
    }
}

// MARK: - String Extensions

extension String {
    var isValidFileName: Bool {
        !isEmpty && !contains("/") && !contains("\\") && self != "." && self != ".."
    }

    func truncated(to maxLength: Int, trailing: String = "...") -> String {
        if count > maxLength {
            return String(prefix(maxLength - trailing.count)) + trailing
        }
        return self
    }
}

// MARK: - URL Extensions

extension URL {
    var isDirectory: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }

    var fileSize: Int64? {
        guard let size = try? resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return nil
        }
        return Int64(size)
    }
}

// MARK: - View Extensions

extension View {
    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}

// MARK: - Date Extensions

extension Date {
    var iso8601String: String {
        ISO8601DateFormatter().string(from: self)
    }

    static func fromISO8601(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}

// MARK: - Color Extensions

extension Color {
    static let cloudBlue = Color(red: 0.216, green: 0.478, blue: 0.847)
    static let successGreen = Color(red: 0.2, green: 0.8, blue: 0.4)
    static let warningOrange = Color(red: 1.0, green: 0.6, blue: 0.0)
    static let errorRed = Color(red: 0.9, green: 0.2, blue: 0.2)
}

