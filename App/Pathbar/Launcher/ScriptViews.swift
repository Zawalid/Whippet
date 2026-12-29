import PathbarCore
import SwiftUI

/// Where one types in a terminal.
struct PromptSign: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 1.6, y: 2.7))
            path.addLine(to: CGPoint(x: 5.5, y: 6.6))
            path.addLine(to: CGPoint(x: 1.6, y: 10.5))
            path.move(to: CGPoint(x: 7, y: 11.3))
            path.addLine(to: CGPoint(x: 12.8, y: 11.3))
        }
        .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

/// The same, large and in a window.
struct TerminalPicture: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).inset(by: 1.3).stroke(lineWidth: 2.6)
            Path { path in
                path.move(to: CGPoint(x: 12, y: 12))
                path.addLine(to: CGPoint(x: 20, y: 20))
                path.addLine(to: CGPoint(x: 12, y: 28))
                path.move(to: CGPoint(x: 26, y: 28.5))
                path.addLine(to: CGPoint(x: 39, y: 28.5))
            }
            .stroke(style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 51, height: 42)
        .frame(height: 64)
    }
}

/// Lists what the project can run. Lit while that is shown, and then goes back to the files.
struct ScriptsButton: View {
    let isOn: Bool
    let showsTitle: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                PromptSign()
                if showsTitle { Text("Scripts").font(.system(size: 14)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(isOn ? Theme.accentText : Theme.text2)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(isHovered ? Theme.highlight : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isOn ? "Back to the files (⌘E)" : "What this project can run (⌘E)")
        .accessibilityLabel("Scripts")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// In front of the field while words are written behind a script.
struct ScriptOpening: View {
    let script: Script

    var body: some View {
        Text("\(Text(script.opening).foregroundStyle(Theme.text2))\(Text(script.name).foregroundStyle(Theme.accentText))")
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 340, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.trailing, 4)
    }
}

/// What a script does and exactly what will be typed, and where.
struct ScriptPreview: View {
    let sheet: ScriptSheet

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 7) {
                Text(sheet.title).font(.system(size: 30, weight: .semibold)).tracking(-0.6).lineLimit(1).truncationMode(.middle).help(sheet.title).accessibilityAddTraits(.isHeader)
                if !sheet.about.isEmpty { said(sheet.about).foregroundStyle(Theme.text2) }
                if let warning = sheet.warning { said(warning).foregroundStyle(Theme.changedText) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 14)
            VStack(alignment: .leading, spacing: 6) {
                Text(sheet.folder).foregroundStyle(Theme.text3)
                Text(sheet.command).textSelection(.disabled)
                if let stands = sheet.stands { Text(stands).foregroundStyle(Theme.text3) }
            }
            .font(.system(size: 13, design: .monospaced))
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func said(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).lineSpacing(3.5).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 470, alignment: .leading)
    }
}

/// How the script itself says it can be called.
struct ScriptWays: View {
    let ways: [Script.Way]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(ways.enumerated()), id: \.offset) { index, way in
                VStack(alignment: .leading, spacing: 2) {
                    Text(way.line).font(.system(size: 12.5, design: .monospaced))
                    if !way.note.isEmpty { Text(way.note).font(.system(size: 12.5)).foregroundStyle(Theme.text2) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(index.isMultiple(of: 2) ? Theme.stripe : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Before something is run that may send something out, or lose something.
struct AskView: View {
    let model: LauncherModel
    let asking: LauncherModel.Asking

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Run \(asking.script.name)?").font(.system(size: 15, weight: .semibold)).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(asking.reason).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.text2).padding(.top, 4).padding(.bottom, 8)
                // All of it can be read before it is answered.
                ScrollView { Text(asking.command).font(.system(size: 12.5, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading) }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 160)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 10)
            row("Run it", key: "↩", isYes: true) { PromptSign() }
            row("Do not run it", key: "esc", isYes: false) { Image(systemName: "xmark").font(.system(size: 12, weight: .medium)) }
        }
        .frame(width: 330)
        .modifier(MenuSurface())
        .accessibilityElement(children: .contain)
    }

    private func row(_ title: String, key: String, isYes: Bool, @ViewBuilder icon: () -> some View) -> some View {
        Button {
            // The second click of a double-click is no answer.
            if isYes, let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }
            model.answer(isYes)
        } label: {
            HStack(spacing: 10) {
                icon().foregroundStyle(Theme.text2).frame(width: 18, height: 18)
                Text(title)
                Spacer(minLength: 0)
                Text(key).font(.system(size: 12.5)).foregroundStyle(Theme.text3)
            }
            .modifier(MenuRow(isSelected: asking.isOnYes == isYes))
        }
        .buttonStyle(.plain)
        .modifier(PointerMoved { if model.asking?.isOnYes != isYes { model.asking?.isOnYes = isYes } })
        .accessibilityAddTraits(asking.isOnYes == isYes ? .isSelected : [])
    }
}
