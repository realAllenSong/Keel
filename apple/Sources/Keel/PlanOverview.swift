import Charts
import KeelCore
import SwiftUI

/// 规划 at a glance (DESIGN.md: one plain sentence, then the three answers): will cash last the
/// next 24 months, what the money may become under your way of investing and the market's, and
/// how far the target is. Your assumptions sit beside them as quiet rows.

extension BridgeOut {
    /// The first `n` months: their rows, lowest month and first month below zero.
    func window(_ n: Int) -> (rows: [BridgeMonth], low: BridgeMonth?, short: BridgeMonth?) {
        let r = Array(rows.prefix(n))
        return (r, r.min { $0.balance < $1.balance }, r.first { $0.balance < 0 })
    }
}

/// Which projection the long-run chart shows.
enum PlanBasis: Hashable { case mine, market }

// MARK: - the sentence

struct PlanHeadline: View {
    let bridge: BridgeOut?
    let mine: SimOut?
    let market: SimOut?
    let investing: InvestingPlan?
    let target: PlanTarget?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            sentence.font(.serif(32)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if let sub { Text(sub).font(.ui(13.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var main: SimOut? { mine ?? market }

    private var sentence: Text {
        var t = Text("")
        if let w = bridge?.window(24), let low = w.low {
            if let short = w.short {
                t = t + Text(L("两年内现金在 {m} 会不够，", ["m": PlanText.month(short.month)])) + Text(L("最多差 {x}", ["x": planUSD(-low.balance)])).foregroundColor(Theme.signal)
            } else {
                t = t + Text(L("两年内现金一直够用，最紧是 ")) + Text(L("{m}（约 {x}）", ["m": PlanText.month(low.month), "x": planUSD(low.balance)])).foregroundColor(Theme.signal)
            }
        }
        if let s = main, let ten = s.median(atYear: 10) {
            let how = investing != nil && mine != nil ? L("按你的投资方案") : L("按大盘历史")
            t = t + Text(L("；{how}，10 年后中位数约 {x}", ["how": how, "x": compactUSD(ten)]))
            if let target, let y = s.year(reaching: target.amount) {
                t = t + Text(L("，大约 {n} 年到{goal}", ["n": max(0, y - PlanMonth.year(after: 0)), "goal": target.short]))
            }
        }
        return t + Text(L("。"))
    }

    private var sub: String? {
        guard let b = bridge else { return nil }
        var parts = [L("今天美元现金 {x}", ["x": planUSD(b.start)])]
        if mine != nil, let m = market, let ten = m.median(atYear: 10) {
            var s = L("按大盘历史算，10 年后约 {x}", ["x": compactUSD(ten)])
            if let target, let y = m.year(reaching: target.amount) { s += L("，{n} 年到目标", ["n": max(0, y - PlanMonth.year(after: 0))]) }
            parts.append(s)
        }
        return parts.joined(separator: L("。")) + L("。")
    }
}

/// "$10,359" under $100k, "$2.5M" above: small amounts stay exact.
func planUSD(_ v: Double) -> String { abs(v) < 100_000 ? Format.money(Decimal(v), currency: "USD", digits: 0) : compactUSD(v) }

enum PlanText {
    /// "2027 年 6 月"
    static func month(_ ym: String) -> String {
        let p = ym.split(separator: "-")
        guard p.count == 2, let y = Int(p[0]), let m = Int(p[1]) else { return ym }
        return L10n.current == .zh ? L("{y} 年 {m} 月", ["y": y, "m": m]) : Format.month(ym)
    }
}

// MARK: - 01 cash, month by month

struct CashLine: View {
    let bridge: BridgeOut
    let phases: [PlanPhase]
    let events: [LifeEvent]

    private var rows: [BridgeMonth] { bridge.window(24).rows }
    private var low: BridgeMonth? { bridge.window(24).low }
    /// Zero (or the lowest point) to a little above the highest, with room for the pin labels.
    private var domain: ClosedRange<Double> {
        let v = rows.map(\.balance)
        return min(0, v.min() ?? 0)...max(1, (v.max() ?? 1) * 1.25)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(rows, id: \.month) { r in
                    AreaMark(x: .value("month", r.month), y: .value("cash", r.balance))
                        .foregroundStyle(Theme.ink.opacity(0.06))
                    LineMark(x: .value("month", r.month), y: .value("cash", r.balance))
                        .foregroundStyle(Theme.ink).lineStyle(StrokeStyle(lineWidth: 1.8))
                }
                ForEach(Array(pins.enumerated()), id: \.element.month) { i, p in
                    RuleMark(x: .value("month", p.month), yStart: .value("cash", domain.lowerBound), yEnd: .value("cash", domain.upperBound * (i.isMultiple(of: 2) ? 1 : 0.88)))
                        .foregroundStyle(Theme.rule).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Text(p.text).font(.ui(10.5)).foregroundStyle(Theme.muted).fixedSize()
                        }
                }
                if let low {
                    PointMark(x: .value("month", low.month), y: .value("cash", low.balance))
                        .foregroundStyle(Theme.signal).symbolSize(70)
                        .annotation(position: .topTrailing, spacing: 6) {
                            Text(L("最低 {x}", ["x": planUSD(low.balance)])).font(.ui(11.5, .semibold)).foregroundStyle(Theme.signal)
                        }
                }
            }
            .chartXAxis {
                AxisMarks(values: rows.enumerated().filter { $0.offset % 3 == 0 }.map(\.element.month)) { v in
                    AxisValueLabel { if let m = v.as(String.self) { Text(m.replacingOccurrences(of: "-", with: ".")).font(.ui(10.5)) } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine().foregroundStyle(Theme.border.opacity(0.7))
                    AxisValueLabel { if let d = v.as(Double.self) { Text(compactUSD(d)).font(.ui(10.5)) } }
                }
            }
            .chartYScale(domain: domain)
            .frame(height: 230)
            stageBands
        }
    }

    /// The big dated events (≥ $5,000), at most one label per month.
    private var pins: [(month: String, text: String)] {
        var seen = Set<String>()
        return events.compactMap { e in
            guard let d = e.date, abs(e.amount) >= 5000, rows.contains(where: { $0.month == d }), !seen.contains(d) else { return nil }
            seen.insert(d)
            let name = (e.label ?? "").replacingOccurrences(of: #"（.*?）|\(.*?\)"#, with: "", options: .regularExpression)
            return (d, name.count > 8 ? String(name.prefix(8)) + "…" : name)
        }
    }

    /// Life stages as labelled spans under the axis, on the same month scale.
    private var stageBands: some View {
        GeometryReader { g in
            let n = max(1, rows.count)
            let colW = g.size.width / CGFloat(n)
            ZStack(alignment: .topLeading) {
                ForEach(Array(phases.enumerated()), id: \.offset) { _, p in
                    if let a = index(p.start, clampLow: true), let b = index(p.end, clampLow: false), b >= a {
                        let x0 = CGFloat(a) * colW, w = CGFloat(b - a + 1) * colW
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 0) {
                                Rectangle().fill(Theme.ink).frame(width: 1, height: 7)
                                Rectangle().fill(Theme.ink).frame(height: 1)
                            }
                            if w > 70 {
                                Text(w > 150 ? p.label : String(p.label.split(whereSeparator: { " ·→".contains($0) }).first ?? ""))
                                    .font(.ui(11.5)).foregroundStyle(Theme.ink2).lineLimit(1)
                            }
                        }
                        .frame(width: w - 4, alignment: .leading)
                        .offset(x: x0)
                        .help(p.label)
                    }
                }
            }
        }
        .frame(height: 30)
        .padding(.leading, 46)  // line up with the plot area after the y-axis labels
    }

    private func index(_ month: String, clampLow: Bool) -> Int? {
        if let i = rows.firstIndex(where: { $0.month == month }) { return i }
        guard let first = rows.first?.month, let last = rows.last?.month else { return nil }
        if clampLow, month < first { return 0 }
        if !clampLow, month > last { return rows.count - 1 }
        return nil
    }
}

// MARK: - 02 long run

struct LongRun: View {
    let mine: SimOut?
    let market: SimOut?
    let investing: InvestingPlan?
    @Binding var basis: PlanBasis
    let years = 15

    private var shown: SimOut? { basis == .mine ? (mine ?? market) : market }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if mine != nil, investing != nil {
                Segmented(items: [(PlanBasis.mine, L("按我的投资方案")), (PlanBasis.market, L("按大盘历史"))], selection: $basis, fill: true)
            }
            if let s = shown {
                fan(s).frame(height: 260)
                Text(note(s)).font(.ui(11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                table.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            } else {
                SkeletonRows(count: 4)
            }
        }
    }

    private func fan(_ s: SimOut) -> some View {
        let p = s.percentiles
        let ks = Array(0...min(years, (p["p50"]?.count ?? 1) - 1))
        // Scale on the upper-middle path so the first years stay readable; the outer band is clipped.
        let top = max(mine?.percentiles["p75"].flatMap { years < $0.count ? $0[years] : nil } ?? 0,
                      market?.percentiles["p75"].flatMap { years < $0.count ? $0[years] : nil } ?? 0) * 1.35
        return Chart {
            ForEach(ks, id: \.self) { k in
                AreaMark(x: .value("year", k), yStart: .value("low", min(p["p5"]?[k] ?? 0, top)), yEnd: .value("high", min(p["p95"]?[k] ?? 0, top)),
                         series: .value("band", "outer"))
                    .foregroundStyle(Theme.ink.opacity(0.06))
            }
            ForEach(ks, id: \.self) { k in
                AreaMark(x: .value("year", k), yStart: .value("low", min(p["p25"]?[k] ?? 0, top)), yEnd: .value("high", min(p["p75"]?[k] ?? 0, top)),
                         series: .value("band", "middle"))
                    .foregroundStyle(Theme.ink.opacity(0.12))
            }
            ForEach(ks, id: \.self) { k in
                LineMark(x: .value("year", k), y: .value("median", p["p50"]?[k] ?? 0), series: .value("band", "median"))
                    .foregroundStyle(Theme.ink).lineStyle(StrokeStyle(lineWidth: 2))
            }
            ForEach([5, 10, 15].filter { $0 < (p["p50"]?.count ?? 0) }, id: \.self) { k in
                PointMark(x: .value("year", k), y: .value("median", p["p50"]?[k] ?? 0))
                    .foregroundStyle(Theme.ink).symbolSize(28)
                    .annotation(position: .top, alignment: k == years ? .trailing : .center, spacing: 4) { Text(compactUSD(p["p50"]?[k] ?? 0)).font(.ui(11, .semibold)).foregroundStyle(Theme.ink) }
            }
        }
        .chartYScale(domain: 0...max(top, 1))
        .chartXScale(domain: 0...years)
        .chartXAxis {
            AxisMarks(values: [0, 5, 10, 15]) { v in
                AxisValueLabel { if let k = v.as(Int.self) { Text(k == 0 ? L("今天") : String(PlanMonth.year(after: Double(k)))).font(.ui(10.5)) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { v in
                AxisGridLine().foregroundStyle(Theme.border.opacity(0.7))
                AxisValueLabel { if let d = v.as(Double.self) { Text(compactUSD(d)).font(.ui(10.5)) } }
            }
        }
        .clipped()
    }

    private func note(_ s: SimOut) -> String {
        if basis == .mine, let i = investing, mine != nil {
            return L("按「{l}」：税后实际年化约 {g}，波动约 {v}。线是中位数，深色是中间一半，浅色是九成的可能；扣除通胀，今天的美元。",
                     ["l": i.label, "g": Format.percent(i.growth, digits: 1), "v": Format.percent(i.vol)])
        }
        return L("按 1928 年以来的大盘历史抽样，你现在的配置实际年化约 {r}。线是中位数，深色是中间一半，浅色是九成的可能；扣除通胀，今天的美元。",
                 ["r": Format.percent(s.expectedReturn, digits: 1)])
    }

    private var table: some View {
        let both = mine != nil && investing != nil
        return Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 0) {
            GridRow {
                Text(L("中位数")).gridColumnAlignment(.leading)
                if both { Text(L("我的方案")) }
                Text(L("大盘历史"))
            }
            .font(.ui(11.5)).foregroundStyle(Theme.muted).padding(.bottom, 6)
            Hairline(color: Theme.rule).gridCellUnsizedAxes(.horizontal)
            ForEach([1, 3, 5, 10, 20], id: \.self) { k in
                GridRow {
                    Text(L("{n} 年后 · {y}", ["n": k, "y": PlanMonth.year(after: Double(k))])).font(.ui(12.5)).foregroundStyle(Theme.ink2)
                    if both { cell(mine?.median(atYear: k), on: basis == .mine) }
                    cell(market?.median(atYear: k), on: basis == .market || !both)
                }
                .padding(.vertical, 7)
                Hairline(color: Theme.border.opacity(0.6)).gridCellUnsizedAxes(.horizontal)
            }
        }
    }

    private func cell(_ v: Double?, on: Bool) -> some View {
        Text(v.map(compactUSD) ?? "—").font(.mono(12.5, on ? .semibold : .regular)).foregroundStyle(on ? Theme.ink : Theme.muted)
    }
}

// MARK: - 03 the target

struct PlanTarget: Equatable {
    let label: String
    let short: String
    let amount: Double
}

struct TargetBlock: View {
    let target: PlanTarget
    let mine: SimOut?
    let market: SimOut?
    let investing: InvestingPlan?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(compactUSD(target.amount)).font(.serif(40)).foregroundStyle(Theme.ink)
                Text(target.label).font(.ui(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let mine, investing != nil { line(L("我的方案"), mine, accent: true) }
                if let market { line(L("大盘历史"), market, accent: mine == nil || investing == nil) }
            }
            Text(L("点是中位数，条是中间一半的模拟到达的年份。")).font(.ui(11)).foregroundStyle(Theme.muted)
        }
    }

    private var now: Int { PlanMonth.year(after: 0) }

    private func line(_ name: String, _ s: SimOut, accent: Bool) -> some View {
        let median = s.year(reaching: target.amount)
        let early = s.year(reaching: target.amount, percentile: "p75")
        let late = s.year(reaching: target.amount, percentile: "p25")
        let span = 40.0
        let color = accent ? Theme.signal : Theme.ink
        return HStack(spacing: 10) {
            Text(name).font(.ui(12.5)).foregroundStyle(Theme.ink2).frame(width: 64, alignment: .leading)
            GeometryReader { g in
                let x = { (y: Int) in CGFloat(min(Double(y - now), span) / span) * g.size.width }
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.border).frame(height: 1)
                    if let e = early {
                        Capsule().fill(color.opacity(0.3))
                            .frame(width: max(6, x(late ?? (now + Int(span))) - x(e)), height: 6).offset(x: x(e))
                    }
                    if let m = median { Circle().fill(color).frame(width: 10, height: 10).offset(x: x(m) - 5) }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 16)
            Text(median.map { L("{n} 年 · {y}", ["n": $0 - now, "y": $0]) } ?? L("40 年内达不到"))
                .font(.mono(12, .semibold)).foregroundStyle(median == nil ? Theme.muted : color).frame(width: 96, alignment: .trailing)
        }
    }
}

// MARK: - quiet rows

/// A secondary block as one line that opens (DESIGN.md: quiet row that expands).
struct QuietRow<Content: View>: View {
    let title: String
    var summary: String = ""
    var flag: String?
    @ViewBuilder let content: () -> Content
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted).frame(width: 12)
                    Text(title).font(.ui(13.5)).foregroundStyle(Theme.ink)
                    Text(summary).font(.ui(12)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 6)
                    if let flag {
                        Text(flag).font(.ui(11)).foregroundStyle(Theme.signal)
                            .padding(.horizontal, 7).padding(.vertical, 1)
                            .overlay(Capsule().stroke(Theme.signal.opacity(0.7), lineWidth: 1))
                    }
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            if open { content().padding(.leading, 20).padding(.bottom, 12) }
            Hairline(color: Theme.border.opacity(0.7))
        }
    }
}

/// How you invest: the rate you plan on, how much it swings, and a note (e.g. Investor-Pro's
/// account plan). Off = the plan follows the market's history only.
struct InvestingEditor: View {
    let plan: InvestingPlan?
    let change: (InvestingPlan?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let p = plan {
                HStack {
                    Text(L("名字")).font(.ui(12.5)).foregroundStyle(Theme.ink).frame(width: 96, alignment: .leading)
                    TextInput(text: p.label) { v in var q = p; q.label = v; change(q) }
                }
                HStack {
                    Text(L("税后实际年化")).font(.ui(12.5)).foregroundStyle(Theme.ink).frame(width: 96, alignment: .leading)
                    NumberField(value: p.growth * 100, width: 70) { v in var q = p; q.growth = v / 100; change(q) }
                    Text("%").font(.mono(11.5)).foregroundStyle(Theme.muted)
                    Text(L("复利，扣除通胀和税")).font(.ui(11)).foregroundStyle(Theme.muted)
                }
                HStack {
                    Text(L("每年波动")).font(.ui(12.5)).foregroundStyle(Theme.ink).frame(width: 96, alignment: .leading)
                    NumberField(value: p.vol * 100, width: 70) { v in var q = p; q.vol = max(1, v) / 100; change(q) }
                    Text("%").font(.mono(11.5)).foregroundStyle(Theme.muted)
                    Text(L("20% 左右时，最深可能跌 40% 上下")).font(.ui(11)).foregroundStyle(Theme.muted)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("说明")).font(.ui(12.5)).foregroundStyle(Theme.ink)
                    TextInput(text: p.note ?? "") { v in var q = p; q.note = v.isEmpty ? nil : v; change(q) }
                }
                LinkButton(title: L("不用自己的方案，只看大盘历史"), arrow: false) { change(nil) }
            } else {
                Text(L("现在只按大盘历史推算。如果你有自己的投资方式，写下打算的年化和波动，规划会两种并排给你看。"))
                    .font(.ui(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                LinkButton(title: L("＋ 写下我的投资方案"), arrow: false) {
                    change(InvestingPlan(label: L("我的投资方案"), growth: 0.07, vol: 0.16))
                }
            }
        }
    }
}
