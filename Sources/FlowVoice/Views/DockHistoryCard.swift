import SwiftUI
import AppKit

// MARK: - Voice identity mark
//
// A small static bar glyph that marks a card as a voice capture. Fixed heights,
// accent tinted. Not animated: it is an identity mark, not a meter.

struct VoiceGlyph: View {
    var color: Color
    var heights: [CGFloat] = [0.45, 0.85, 0.6, 1.0, 0.5]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, h in
                Capsule(style: .continuous)
                    .fill(color)
                    .frame(width: 2, height: 14 * h)
            }
        }
        .frame(width: 24, height: 24)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color.opacity(0.14))
        )
    }
}

// MARK: - Dock history card

struct DockHistoryCard: View {
    let record: TranscriptionRecord
    let accent: Color
    let isCopied: Bool
    let onCopy: () -> Void
    let onRetry: () -> Void

    @State private var hovering = false
    @State private var appeared = false

    private var isFailed: Bool { record.status == .failed }
    private var markColor: Color { isFailed ? Color(red: 0.95, green: 0.35, blue: 0.35) : accent }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VoiceGlyph(color: markColor)

            VStack(alignment: .leading, spacing: 7) {
                Text(record.text)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                metaRow
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(cardBackground)
        .overlay(cardBorder)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(hovering ? 0.4 : 0.28),
                radius: hovering ? 12 : 7, x: 0, y: hovering ? 5 : 3)
        .shadow(color: markColor.opacity(hovering ? 0.22 : 0),
                radius: 10, x: 0, y: 0)
        .scaleEffect(hovering ? 1.012 : 1.0)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 8)
        .onHover { h in
            withAnimation(.easeOut(duration: 0.18)) { hovering = h }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.28)) { appeared = true }
        }
    }

    private var metaRow: some View {
        HStack(spacing: 7) {
            Text(record.date, style: .relative)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundColor(.white.opacity(0.34))

            if record.duration > 0 {
                Text("\(Int(record.duration))s")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.28))
            }

            if record.wasEnhanced {
                badge("Enhanced", tint: Color(red: 0.7, green: 0.5, blue: 0.95), icon: "sparkles")
            }
            if isFailed {
                badge("Failed", tint: Color(red: 0.95, green: 0.4, blue: 0.4), icon: "exclamationmark.triangle.fill")
            }

            Spacer(minLength: 0)

            if isFailed { retryControl }
            copyControl
        }
    }

    private func badge(_ text: String, tint: Color, icon: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 7, weight: .bold))
            Text(text).font(.system(size: 8, weight: .bold))
        }
        .foregroundColor(tint)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(tint.opacity(0.16)))
    }

    private var retryControl: some View {
        Button(action: onRetry) {
            HStack(spacing: 3) {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 9))
                Text("Retry").font(.system(size: 9, weight: .medium))
            }
            .foregroundColor(Color(red: 1.0, green: 0.6, blue: 0.3))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color(red: 1.0, green: 0.6, blue: 0.3).opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    private var copyControl: some View {
        Button(action: onCopy) {
            HStack(spacing: 3) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc").font(.system(size: 9))
                Text(isCopied ? "Copied" : "Copy").font(.system(size: 9, weight: .medium))
            }
            .foregroundColor(isCopied ? Color(red: 0.35, green: 0.9, blue: 0.55) : .white.opacity(hovering ? 0.7 : 0.45))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(isCopied ? 0.1 : (hovering ? 0.08 : 0.05))))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: isCopied)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(
                LinearGradient(
                    colors: isFailed
                        ? [Color(red: 0.3, green: 0.1, blue: 0.1).opacity(0.5), Color.white.opacity(0.02)]
                        : [Color.white.opacity(0.07), Color.white.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom
                )
            )
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(
                isFailed
                    ? Color(red: 0.95, green: 0.35, blue: 0.35).opacity(hovering ? 0.4 : 0.22)
                    : Color.white.opacity(hovering ? 0.14 : 0.07),
                lineWidth: 0.75
            )
    }
}
