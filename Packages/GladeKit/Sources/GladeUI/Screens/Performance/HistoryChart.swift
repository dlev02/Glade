import Foundation

enum HistoryChart {
  /// One reading, 0–100.
  struct Point: Identifiable, Equatable {
    var date: Date
    var value: Double
    var id: Date { date }
  }
}
