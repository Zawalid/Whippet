import AppKit
import PathbarCore
import SwiftUI

/// Three lines, the longest first.
struct LargestSign: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2.4) { ForEach([13, 9, 4.5], id: \.self) { Capsule().frame(width: $0, height: 1.9) } }
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
    }
}

/// Above a list by size: what is in the folder, the largest files, or what builds left behind.
struct SpaceSwitch: View {
    let chosen: SpaceView
    let choose: (SpaceView) -> Void

    var body: some View {
        Segments(choices: SpaceView.allCases, title: \.title, chosen: chosen, choose: choose)
            .padding(.top, 4)
            .padding(.bottom, 8)
            .help("The next one with ⌘S")
            .accessibilityElement(children: .contain)
            .accessibilityLabel("What takes up space")
    }
}

/// A few choices side by side in a well, one of them chosen.
struct Segments<Choice: Hashable>: View {
    let choices: [Choice]
    let title: (Choice) -> String
    let chosen: Choice
    /// The arrows change it.
    var isFocused = false
    let choose: (Choice) -> Void

    var body: some View {
        EvenRoom(spacing: 2) {
            ForEach(choices, id: \.self) { choice in
                let isOn = choice == chosen, shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                Button { choose(choice) } label: {
                    Text(title(choice)).font(.system(size: 12.5, weight: isOn ? .medium : .regular)).lineLimit(1).fixedSize()
                        .foregroundStyle(isOn ? Theme.text : Theme.text2)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(isOn ? Theme.highlight : .clear, in: shape)
                        .overlay { if isOn { shape.strokeBorder(isFocused ? Theme.accentText : Theme.keyEdge, lineWidth: isFocused ? 1.5 : 0.5) } }
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(height: 32)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// One beside the other, each as wide as it needs, with the same room to spare.
private struct EvenRoom: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = subviews.map { $0.sizeThatFits(.zero).width }, gaps = spacing * CGFloat(max(subviews.count - 1, 0))
        let spare = (bounds.width - gaps - widths.reduce(0, +)) / CGFloat(max(subviews.count, 1))
        var x = bounds.minX
        for (view, width) in zip(subviews, widths) {
            let size = ProposedViewSize(width: width + spare, height: bounds.height)
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: size)
            x += width + spare + spacing
        }
    }
}

/// At the bottom: how much it all is, how far weighing is, or what the marked ones would give back.
struct SpaceBarView: View {
    let bar: LauncherModel.SpaceBar
    let press: (LauncherModel.SpaceBar.Button) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(bar.foot.strong).fontWeight(.medium).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            if !bar.foot.rest.isEmpty { Text(bar.foot.rest).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.tail) }
            switch bar.button {
            case .stop: StopButton(help: "Stop weighing. What is known stays.") { press(.stop) }
            case .goOn: Button("Go on") { press(.goOn) }.buttonStyle(.plain).fontWeight(.medium).foregroundStyle(Theme.accentText).fixedSize()
            case nil: EmptyView()
            }
        }
        .monospacedDigit()
        .font(.system(size: 12.5))
        .padding(.leading, 14)
        .padding(.trailing, bar.button == .stop ? 10 : 14)
        .frame(height: Theme.footerHeight)
        .modifier(FloatingPill())
        .accessibilityElement(children: .contain)
    }
}

struct StopButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.text2).frame(width: 16, height: 16).contentShape(Circle()) }
            .buttonStyle(.plain)
            .help(help)
            .accessibilityLabel("Stop")
    }
}

/// How much something is and what it is made of.
struct SpacePreview: View {
    let sheet: SpaceSheet

    /// The largest part is the strongest.
    private static let strengths: [Double] = [1, 0.72, 0.52, 0.38, 0.28, 0.16]
    /// More than these cannot be looked through here.
    private static let most = 12

    private func strength(_ index: Int) -> Double { Self.strengths[min(index, Self.strengths.count - 1)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(sheet.size).font(.system(size: 42, weight: .semibold)).tracking(-1).monospacedDigit().lineLimit(1)
            Text(sheet.line).font(.system(size: 14)).foregroundStyle(sheet.isCaution ? Theme.changedText : Theme.text2).lineLimit(1).truncationMode(.middle).help(sheet.line).padding(.top, 3)
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        if !sheet.parts.isEmpty {
            if !sheet.isSeveral { strip.frame(height: 12).padding(.horizontal, 10).padding(.bottom, 10) }
            let shown = sheet.parts.count > Self.most ? sheet.parts.prefix(Self.most - 1) : sheet.parts[...]
            ForEach(Array(shown.enumerated()), id: \.offset) { index, part in line(part, index) }
            if sheet.parts.count > shown.count {
                Text("and \((sheet.parts.count - shown.count).formatted()) more").font(.system(size: 13)).foregroundStyle(Theme.text3).padding(.horizontal, 10).frame(height: 32)
            }
        }
    }

    private var strip: some View {
        GeometryReader { place in
            let gaps = CGFloat(sheet.parts.count - 1) * 2, all = max(sheet.parts.reduce(0) { $0 + $1.share }, 0.0001)
            HStack(spacing: 2) {
                ForEach(Array(sheet.parts.enumerated()), id: \.offset) { index, part in
                    Theme.accentText.opacity(strength(index)).frame(width: max((place.size.width - gaps) * part.share / all, 2))
                }
            }
            .frame(width: place.size.width, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .accessibilityHidden(true)
    }

    private func line(_ part: SpaceSheet.Part, _ index: Int) -> some View {
        HStack(spacing: 10) {
            if sheet.isSeveral {
                ItemIcon(path: part.path, name: part.name, isFolder: part.isFolder, size: 20)
            } else {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Theme.accentText.opacity(strength(index))).frame(width: 9, height: 9)
            }
            Text(part.name).fontWeight(part.isRest ? .regular : .medium).foregroundStyle(part.isRest ? Theme.text2 : Theme.text).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Text(part.size).foregroundStyle(Theme.text2).monospacedDigit().fixedSize()
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(height: 32)
        .accessibilityElement(children: .combine)
    }
}
