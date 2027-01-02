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
