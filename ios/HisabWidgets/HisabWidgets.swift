import SwiftUI
import WidgetKit

// The app works out every figure and word for the coming days; these widgets
// only draw today's.

// MARK: - What the app hands over

struct WidgetRow: Codable {
  let name, sub, amount, link: String
  let collect: Bool
}

struct WidgetDay: Codable {
  let day, date, month, get, give, net, netLabel, collect, pay: String
  let netSign, count, progress: Int
  let hasCollect, hasPay: Bool
  let due, next: [WidgetRow]
  let earned, earnedOf, earnedBoth, nextLine, lockLine, lockTitle, lockSub, lockMore: String
}

struct WidgetData: Codable {
  let labels: [String: String]
  let days: [WidgetDay]
}

struct Entry: TimelineEntry {
  let date: Date
  let day: WidgetDay?
  let labels: [String: String]

  func t(_ key: String) -> String { labels[key] ?? "" }
}

struct Provider: TimelineProvider {
  private func load() -> WidgetData? {
    let raw = UserDefaults(suiteName: "group.com.raushan.khatabook")?.string(forKey: "data")
    return raw.flatMap { try? JSONDecoder().decode(WidgetData.self, from: Data($0.utf8)) }
  }

  private var entries: [Entry] {
    guard let data = load() else { return [Entry(date: Date(), day: nil, labels: [:])] }
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyy-MM-dd"
    let today = format.string(from: Date())
    // Today's, or the last one there is, then each later one from its midnight.
    let current = data.days.last(where: { $0.day <= today }) ?? data.days.first
    var list = [Entry(date: Date(), day: current, labels: data.labels)]
    for day in data.days where day.day > today {
      if let start = format.date(from: day.day) {
        list.append(Entry(date: start, day: day, labels: data.labels))
      }
    }
    return list
  }

  func placeholder(in context: Context) -> Entry { Entry(date: Date(), day: nil, labels: [:]) }

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(entries[0])
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

// MARK: - The design's colours and pieces

private func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
  Color(
    UIColor { traits in
      let v = traits.userInterfaceStyle == .dark ? dark : light
      return UIColor(
        red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
        blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    })
}

private let cBg = adaptive(0xFFFFFF, 0x0E1420)
private let cText = adaptive(0x111827, 0xF3F4F6)
private let cMute = adaptive(0x8A93A3, 0x8590A5)
private let cLine = adaptive(0xEEF0F4, 0x1D2535)
private let cSoft = adaptive(0xF5F6F9, 0x171F2E)
private let cGet = adaptive(0x059669, 0x34D399)
private let cGive = adaptive(0xDC2626, 0xF87171)
private let cWarn = adaptive(0xB45309, 0xFBBF24)
private let cBrand = adaptive(0x4F46E5, 0x4F46E5)

private func tone(_ sign: Int) -> Color { sign > 0 ? cGet : sign < 0 ? cGive : cMute }

private func link(_ to: String) -> URL {
  var parts = URLComponents()
  parts.scheme = "hisabdiary-widget"
  parts.host = "open"
  parts.queryItems = [URLQueryItem(name: "link", value: to)]
  return parts.url!
}

private struct Words: View {
  let text: String
  var size: CGFloat = 11
  var weight: Font.Weight = .regular
  var color: Color = cMute

  init(_ text: String, _ size: CGFloat = 11, _ weight: Font.Weight = .regular, _ color: Color = cMute) {
    self.text = text
    self.size = size
    self.weight = weight
    self.color = color
  }

  var body: some View {
    Text(text).font(.system(size: size, weight: weight)).foregroundColor(color)
      .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
  }
}

private struct Head: View {
  let title: String
  var corner = ""

  var body: some View {
    HStack(spacing: 6) {
      Text("₹").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
        .frame(width: 18, height: 18)
        .background(RoundedRectangle(cornerRadius: 5).fill(cBrand))
      Words(title, 11, .semibold)
      Spacer(minLength: 4)
      Words(corner)
    }
  }
}

private struct Rows: View {
  let rows: [WidgetRow]
  var warn = false
  var pad: CGFloat = 2

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        if index > 0 { cLine.frame(height: 1) }
        Link(destination: link(row.link)) {
          HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
              Words(row.name, 12, .medium, cText)
              Words(row.sub, 10, .regular, warn ? cWarn : cMute)
            }
            Spacer(minLength: 4)
            Words(row.amount, 12, .semibold, row.collect ? cGet : cGive)
          }
          .padding(.vertical, pad)
        }
      }
    }
  }
}

private struct Calm: View {
  let entry: Entry
  let day: WidgetDay

  var body: some View {
    VStack(spacing: 4) {
      Words("✓", 24, .bold, cGet)
      Words(entry.t("nothingToday"), 12)
      Words(day.nextLine, 12)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct Pair: View {
  let label, amount: String
  let color: Color
  var size: CGFloat = 11

  var body: some View {
    HStack(spacing: 3) {
      Words(label, size)
      Words(amount, size, .semibold, color)
    }
  }
}

// MARK: - The widgets

private struct BalanceView: View {
  let entry: Entry
  let day: WidgetDay

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Head(title: entry.t("app"))
      Spacer(minLength: 0)
      Words(entry.t("willGet"))
      Words(day.get, 27, .bold, cGet)
      HStack {
        Words(entry.t("willGive"), 12)
        Spacer(minLength: 4)
        Words(day.give, 12, .semibold, cGive)
      }
      .padding(.top, 8)
    }
    .padding(15)
    .widgetURL(link("home"))
  }
}

private struct DueView: View {
  let entry: Entry
  let day: WidgetDay

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Head(title: entry.t(day.count == 0 ? "due" : "dueNow"))
      if day.count == 0 {
        Calm(entry: entry, day: day)
      } else {
        Spacer(minLength: 0)
        Words("\(day.count)", 34, .bold, cWarn)
        Words(entry.t("needAttention"))
        VStack(alignment: .leading, spacing: 2) {
          if day.hasCollect { Pair(label: entry.t("collect"), amount: day.collect, color: cGet, size: 12) }
          if day.hasPay { Pair(label: entry.t("pay"), amount: day.pay, color: cGive, size: 12) }
        }
        .padding(.top, 8)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(15)
    .widgetURL(link("attention"))
  }
}

private struct InterestView: View {
  let entry: Entry
  let day: WidgetDay

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Head(title: day.month)
      Spacer(minLength: 0)
      Words(entry.t("earned"))
      Words(day.earned, 27, .bold, cGet)
      GeometryReader { box in
        ZStack(alignment: .leading) {
          Capsule().fill(cSoft)
          Capsule().fill(cGet).frame(width: box.size.width * CGFloat(day.progress) / 100)
        }
      }
      .frame(height: 6)
      .padding(.top, 6)
      .padding(.bottom, 4)
      Words(day.earnedOf)
    }
    .padding(15)
    .widgetURL(link("reports"))
  }
}

private struct Net: View {
  let day: WidgetDay
  let size: CGFloat

  var body: some View {
    Words(day.netLabel)
    Words(day.net, size, .bold, tone(day.netSign))
  }
}

private struct AttentionView: View {
  let entry: Entry
  let day: WidgetDay

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Head(title: entry.t("app"), corner: day.count > 3 ? "+\(day.count - 3) · \(day.date)" : day.date)
      HStack(alignment: .top, spacing: 10) {
        VStack(alignment: .leading, spacing: 0) {
          Net(day: day, size: 23)
          Spacer(minLength: 0)
          Pair(label: entry.t("get"), amount: day.get, color: cGet)
          Pair(label: entry.t("give"), amount: day.give, color: cGive)
        }
        .frame(width: 110, alignment: .leading)
        cLine.frame(width: 1)
        VStack(spacing: 0) {
          if day.count == 0 {
            Calm(entry: entry, day: day)
          } else {
            Rows(rows: day.due, warn: true)
            Spacer(minLength: 0)
          }
        }
      }
    }
    .padding(.horizontal, 15)
    .padding(.vertical, 12)
    .widgetURL(link("home"))
  }
}

private struct UpcomingView: View {
  let entry: Entry
  let day: WidgetDay

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Head(title: entry.t("comingUp"), corner: entry.t("range"))
      if day.next.isEmpty { Words(entry.t("noDates"), 12) }
      Rows(rows: day.next)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 15)
    .padding(.vertical, 12)
    .widgetURL(link("home"))
  }
}

private struct OverviewView: View {
  let entry: Entry
  let day: WidgetDay

  private func section(_ title: String) -> some View {
    Words(title, 11, .semibold).padding(.top, 5)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Head(title: entry.t("app"), corner: day.date)
      VStack(alignment: .leading, spacing: 0) { Net(day: day, size: 30) }.padding(.top, 8)
      HStack(spacing: 4) {
        Pair(label: entry.t("get"), amount: day.get, color: cGet)
        Words("·")
        Pair(label: entry.t("give"), amount: day.give, color: cGive)
      }
      section(entry.t("needsAttention"))
      if day.count == 0 {
        Words("✓ " + entry.t("nothingToday")).padding(.vertical, 4)
      } else {
        Rows(rows: day.due, warn: true, pad: 1.5)
      }
      if !day.next.isEmpty {
        section(entry.t("comingUp"))
        Rows(rows: Array(day.next.prefix(day.count == 0 ? 3 : 2)), pad: 1.5)
      }
      Spacer(minLength: 0)
      HStack {
        Words(entry.t("interestTill"), 12)
        Spacer(minLength: 4)
        Words(day.earnedBoth, 12, .semibold, cGet)
      }
    }
    .padding(15)
    .widgetURL(link("home"))
  }
}

private struct LockView: View {
  @Environment(\.widgetFamily) var family
  let entry: Entry
  let day: WidgetDay

  var body: some View {
    switch family {
    case .accessoryInline:
      Text(day.lockLine)
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        VStack(spacing: 0) {
          Text(day.count == 0 ? "✓" : "\(day.count)").font(.system(size: 22, weight: .bold))
          Text(entry.t("dueShort")).font(.system(size: 10))
        }
      }
      .widgetURL(link("attention"))
    default:
      VStack(alignment: .leading, spacing: 0) {
        Text(day.lockTitle).font(.system(size: 13, weight: .bold))
        Text(day.lockSub).font(.system(size: 12))
        Text(day.lockMore).font(.system(size: 12))
      }
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .widgetURL(link("attention"))
    }
  }
}

// MARK: - Putting them together

extension View {
  @ViewBuilder fileprivate func card(_ filled: Bool) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      containerBackground(for: .widget) { filled ? cBg : Color.clear }
    } else {
      background(filled ? cBg : Color.clear)
    }
  }
}

extension WidgetConfiguration {
  /// The design sets its own margins.
  fileprivate func ownMargins() -> some WidgetConfiguration {
    if #available(iOSApplicationExtension 17.0, *) {
      return contentMarginsDisabled()
    } else {
      return self
    }
  }
}

private func widget<Content: View>(
  _ kind: String, _ name: String, _ about: String, _ families: [WidgetFamily],
  filled: Bool = true,
  @ViewBuilder content: @escaping (Entry, WidgetDay) -> Content
) -> some WidgetConfiguration {
  StaticConfiguration(kind: kind, provider: Provider()) { entry in
    Group {
      if let day = entry.day {
        content(entry, day)
      } else {
        Text("Open Hisab Diary once").font(.system(size: 12)).multilineTextAlignment(.center)
          .padding(8)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .card(filled)
  }
  .configurationDisplayName(name)
  .description(about)
  .supportedFamilies(families)
  .ownMargins()
}

struct BalanceWidget: Widget {
  var body: some WidgetConfiguration {
    widget("balance", "Balance", "What you will get and give.", [.systemSmall]) {
      BalanceView(entry: $0, day: $1)
    }
  }
}

struct DueWidget: Widget {
  var body: some WidgetConfiguration {
    widget("due", "Due now", "Payments that need attention.", [.systemSmall]) {
      DueView(entry: $0, day: $1)
    }
  }
}

struct InterestWidget: Widget {
  var body: some WidgetConfiguration {
    widget("interest", "Interest", "Interest earned till today.", [.systemSmall]) {
      InterestView(entry: $0, day: $1)
    }
  }
}

struct AttentionWidget: Widget {
  var body: some WidgetConfiguration {
    widget("attention", "Balance and due", "Your balance and who needs attention.", [.systemMedium]) {
      AttentionView(entry: $0, day: $1)
    }
  }
}

struct UpcomingWidget: Widget {
  var body: some WidgetConfiguration {
    widget("upcoming", "Coming up", "The next interest and recurring dates.", [.systemMedium]) {
      UpcomingView(entry: $0, day: $1)
    }
  }
}

struct OverviewWidget: Widget {
  var body: some WidgetConfiguration {
    widget("overview", "Overview", "The whole day in one place.", [.systemLarge]) {
      OverviewView(entry: $0, day: $1)
    }
  }
}

struct LockWidget: Widget {
  var body: some WidgetConfiguration {
    widget(
      "lock", "Due payments", "Due payments on the Lock Screen.",
      [.accessoryInline, .accessoryCircular, .accessoryRectangular], filled: false
    ) {
      LockView(entry: $0, day: $1)
    }
  }
}

@main
struct HisabWidgets: WidgetBundle {
  var body: some Widget {
    BalanceWidget()
    DueWidget()
    InterestWidget()
    AttentionWidget()
    UpcomingWidget()
    OverviewWidget()
    LockWidget()
  }
}
