import SwiftUI

/// The title bar shared by the app's sheets.
struct SheetHeader: View {
    let title: String
    let compact: Bool
    let done: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: compact ? 24 : 21, weight: .bold, design: .rounded))
            Spacer()
            Button(action: done) {
                Text("Done").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.ember).padding(.horizontal, 16).frame(height: 38)
                    .background(Color.ember.opacity(0.11), in: Capsule())
            }.buttonStyle(PressStyle()).keyboardShortcut(.defaultAction)
                #if os(macOS)
                // A button has one shortcut, so Esc gets its own.
                .background {
                    Button("Close", action: done).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
                }
                #endif
        }.padding(.horizontal, compact ? 18 : 24).padding(.vertical, compact ? 12 : 11)
    }
}

/// Rows in a rounded box under a small heading.
struct SheetGroup<Rows: View>: View {
    let name: String
    let compact: Bool
    @ViewBuilder let rows: () -> Rows
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SheetHeading(name: name, compact: compact)
            VStack(spacing: 0) { rows() }.padding(.horizontal, 15).padding(.vertical, 4)
                .background(
                    Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.06)))
        }
    }
}

struct SheetHeading: View {
    let name: String
    let compact: Bool
    var body: some View {
        Text(name.uppercased()).tracking(1.1)
            .font((compact ? Font.caption2 : .system(size: 11)).weight(.semibold))
            .foregroundStyle(.white.opacity(0.62)).padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SheetRule: View {
    var body: some View { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
}

/// Scrolls in the app. The offscreen renderer can't draw a scroll view.
struct SheetScroll<Content: View>: View {
    let preview: Bool
    @ViewBuilder let content: () -> Content
    var body: some View {
        if preview {
            GeometryReader { proxy in
                content().fixedSize(horizontal: false, vertical: true)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                    .clipped()
            }
        } else {
            ScrollView { content() }.scrollIndicators(.hidden)
        }
    }
}

/// A button that fills its row.
struct SheetAction: View {
    let title: String
    let icon: String
    let compact: Bool
    let perform: () -> Void
    var body: some View {
        Button(action: perform) {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 20)
                Text(title).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }.font((compact ? Font.subheadline : .system(size: 13)).weight(.medium)).padding(.vertical, 6)
                .frame(minHeight: compact ? 46 : 40)
                .contentShape(Rectangle())
        }.buttonStyle(PressStyle())
    }
}

/// A row that shows its choice and opens a menu.
struct SheetMenu<Items: View>: View {
    let label: String
    let value: String
    let icon: String
    let compact: Bool
    /// The offscreen renderer can't draw a menu.
    let preview: Bool
    @ViewBuilder let items: () -> Items
    var body: some View {
        let row = HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(.white.opacity(0.62)).frame(width: 20)
            Text(label)
            Spacer(minLength: 10)
            Text(value).foregroundStyle(.white.opacity(0.62)).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.up.chevron.down").foregroundStyle(Color.ember).font(
                .system(size: 11, weight: .semibold))
        }.frame(minHeight: compact ? 46 : 41).contentShape(Rectangle())
        if preview {
            row
        } else {
            Menu(content: items, label: { row }).menuStyle(.button).buttonStyle(.plain)
        }
    }
}

/// A label, a slider and a reading.
struct SheetSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Whole steps, so a middle value such as no panning is easy to hit.
    var step: Double?
    let reading: String
    var short: String?
    /// Room for the longest label and reading, so a stack of sliders lines up.
    var columns: (label: CGFloat, reading: CGFloat) = (0, 0)
    let compact: Bool
    var body: some View {
        HStack(spacing: 12) {
            Text(title).lineLimit(2).padding(.vertical, 5).frame(minWidth: columns.label, alignment: .leading).layoutPriority(1)
            LevelControl(value: $value, range: range, step: step).frame(minWidth: 40).frame(height: 42)
                .accessibilityLabel(title).accessibilityValue(reading)
            // The unit won't fit beside the tempo buttons on the smallest iPhone.
            Text(compact ? short ?? reading : reading).monospacedDigit().foregroundStyle(.white.opacity(0.62))
                .font((compact ? Font.footnote : .system(size: 13)).weight(.medium)).lineLimit(1)
                .frame(minWidth: columns.reading, alignment: .trailing)
                .accessibilityHidden(true).layoutPriority(1)
        }.frame(minHeight: compact ? 46 : 41)
    }
}

/// The three dots at the end of a row.
struct SheetMore<Items: View>: View {
    let name: String
    let preview: Bool
    @ViewBuilder let items: () -> Items
    var body: some View {
        let dots = Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white.opacity(0.62)).frame(width: 44, height: 44).contentShape(Rectangle())
        if preview {
            dots
        } else {
            Menu(content: items, label: { dots }).menuStyle(.button).buttonStyle(.plain)
                .menuIndicator(.hidden).fixedSize().accessibilityLabel("More for \(name)")
        }
    }
}

private struct LevelControl: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    private func set(_ new: Double) {
        let whole = step.map { (new / $0).rounded() * $0 } ?? new
        value = min(range.upperBound, max(range.lowerBound, whole))
    }
    private func place(_ value: Double) -> Double {
        min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))
    }
    #if os(iOS)
    /// The system slider tells a scroll from a drag. Ours took any touch as a new value.
    var body: some View {
        Slider(
            value: Binding(get: { value }, set: { set($0) }), in: range,
            neutralValue: range.lowerBound < 0 ? 0 : nil, label: { EmptyView() }
        ).labelsHidden()
    }
    #else
    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width - 16)
            let progress = place(value)
            // Left and right, or up and down, fill from the middle.
            let start = range.lowerBound < 0 ? w * place(0) + 8 : 0
            let end = w * progress + 8
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15)).frame(height: 5)
                Capsule().fill(Color.ember).frame(width: abs(end - start), height: 5).offset(x: min(start, end))
                Circle().fill(.white).frame(width: 16, height: 16).shadow(
                    color: .black.opacity(0.24), radius: 2, y: 1
                ).offset(x: w * progress)
            }.frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { e in
                        set(range.lowerBound + min(1, max(0, (e.location.x - 8) / w))
                            * (range.upperBound - range.lowerBound))
                    })
        }.accessibilityElement().accessibilityAdjustableAction { direction in
            let amount = step ?? (range.upperBound - range.lowerBound) / 100
            set(value + (direction == .increment ? amount : -amount))
        }
    }
    #endif
}
