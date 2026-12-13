import AppKit
import SightHookCore
import SwiftUI

struct LivePreviewPane: View {
    @ObservedObject var state: AppState
    let watcherID: UUID

    @State private var selectedHistoryID: UUID?
    @State private var showOCRBoxes = false
    @State private var isAdjustingCrop = false
    @State private var draftCrop: NormalizedRect?
    @State private var dragBaseCrop: NormalizedRect?
    @State private var isFineCropStep = false

    private var display: WatcherDisplayState {
        state.displayState(for: watcherID)
    }

    private var watcher: Watcher? {
        state.watcher(id: watcherID)
    }

    private var currentCrop: NormalizedRect? {
        guard let watcher else {
            return nil
        }
        switch watcher.target.mode {
        case .window:
            return watcher.target.window?.normalizedCrop
        case .fixedScreenRegion:
            return watcher.target.fixedRegion?.normalizedCrop
        }
    }

    private var selectedHistory: OCRHistoryEntry? {
        if let selectedHistoryID,
           let entry = display.history.first(where: { $0.id == selectedHistoryID }) {
            return entry
        }
        return display.history.last
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                toolbar

                HStack(alignment: .top, spacing: 14) {
                    previewCard
                        .frame(maxWidth: .infinity)
                    textCard
                        .frame(maxWidth: .infinity)
                }

                InspectorCard(title: "Inline Diff", systemImage: "plus.forwardslash.minus") {
                    InlineDiffView(
                        entry: selectedHistory,
                        fallbackText: display.lastText
                    )
                }

                historyCard
            }
            .padding(18)
        }
        .onAppear {
            if selectedHistoryID == nil {
                selectedHistoryID = display.history.last?.id
            }
        }
        .onChange(of: display.history.map(\.id)) { _, ids in
            if let selectedHistoryID, ids.contains(selectedHistoryID) {
                return
            }
            selectedHistoryID = ids.last
        }
        .onChange(of: watcherID) { _, _ in
            selectedHistoryID = display.history.last?.id
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            if display.isForceChecking {
                ProgressView()
                    .controlSize(.small)
                Text("Checking…")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else if let warning = display.warning {
                Text(warning.message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(AppTheme.warning)
                    .lineLimit(1)
            } else {
                Text("Live preview")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Toggle(isOn: $showOCRBoxes) {
                Text("OCR Boxes")
                    .font(.system(size: 10.5))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(display.ocrLines.isEmpty)
            .help(
                display.ocrLines.isEmpty
                    ? "No OCR line boxes yet. Run a check to populate them."
                    : "Overlay recognized text bounding boxes on the preview."
            )

            Button {
                toggleCropAdjust()
            } label: {
                Label(
                    isAdjustingCrop ? "Done" : "Adjust Crop",
                    systemImage: "crop"
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(currentCrop == nil)
            .help("Fine-tune the capture region without re-opening the fullscreen overlay")

            if let lastOCRAt = display.lastOCRAt {
                Text("Updated \(lastOCRAt.formatted(date: .omitted, time: .standard))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            } else {
                Text("Waiting for first capture")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var previewCard: some View {
        InspectorCard(title: "Live Crop", systemImage: "rectangle.dashed") {
            GeometryReader { geometry in
                previewContent(in: geometry.size)
            }
            .frame(height: 250)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )

            if isAdjustingCrop {
                cropControls
            } else if let image = display.thumbnail {
                Text("\(image.width) × \(image.height) px")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private func previewContent(in size: CGSize) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .underPageBackgroundColor))

            if let image = display.thumbnail {
                imageContent(image: image, in: size)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 28, weight: .ultraLight))
                        .foregroundStyle(.tertiary)
                    Text("No capture yet")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .frame(width: size.width, height: size.height)
            }
        }
    }

    private func imageContent(image: CGImage, in size: CGSize) -> some View {
        let inset: CGFloat = 8
        let available = CGSize(
            width: max(1, size.width - inset * 2),
            height: max(1, size.height - inset * 2)
        )
        let imageSize = CGSize(
            width: CGFloat(image.width),
            height: CGFloat(image.height)
        )
        let fitted = Self.aspectFitRect(size: imageSize, in: available)
        let frame = CGRect(
            x: inset + fitted.minX,
            y: inset + fitted.minY,
            width: fitted.width,
            height: fitted.height
        )

        return ZStack(alignment: .topLeading) {
            Image(decorative: image, scale: 1, orientation: .up)
                .resizable()
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)

            if showOCRBoxes {
                ForEach(Array(display.ocrLines.enumerated()), id: \.offset) { _, line in
                    ocrBox(line: line, imageFrame: frame)
                }
            }

            if isAdjustingCrop, let currentCrop {
                cropOverlay(currentCrop: currentCrop, imageFrame: frame)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func ocrBox(line: OCRLine, imageFrame: CGRect) -> some View {
        let box = line.boundingBox.clamped
        return Rectangle()
            .fill(AppTheme.accent.opacity(0.1))
            .overlay(
                Rectangle()
                    .strokeBorder(AppTheme.accent.opacity(0.9), lineWidth: 1)
            )
            .frame(
                width: max(0, box.width * imageFrame.width),
                height: max(0, box.height * imageFrame.height)
            )
            .offset(
                x: imageFrame.minX + box.x * imageFrame.width,
                y: imageFrame.minY + box.y * imageFrame.height
            )
            .help(line.text)
    }

    @ViewBuilder
    private func cropOverlay(
        currentCrop: NormalizedRect,
        imageFrame: CGRect
    ) -> some View {
        let rect = draftRect(currentCrop: currentCrop, imageFrame: imageFrame)

        Path { path in
            path.addRect(imageFrame)
            path.addRect(rect)
        }
        .fill(Color.black.opacity(0.35), style: FillStyle(eoFill: true))

        Rectangle()
            .strokeBorder(AppTheme.accent, lineWidth: 1.2)
            .frame(width: max(0, rect.width), height: max(0, rect.height))
            .offset(x: rect.minX, y: rect.minY)

        ForEach(CropHandle.allCases, id: \.self) { handle in
            cropHandleView(
                handle: handle,
                rect: rect,
                imageFrame: imageFrame,
                currentCrop: currentCrop
            )
        }
    }

    private func draftRect(
        currentCrop: NormalizedRect,
        imageFrame: CGRect
    ) -> CGRect {
        let draft = (draftCrop ?? currentCrop).clamped
        let width = max(currentCrop.width, 0.0001)
        let height = max(currentCrop.height, 0.0001)

        let rawLeft = (draft.x - currentCrop.x) / width
        let rawTop = (draft.y - currentCrop.y) / height
        let rawRight = (draft.x + draft.width - currentCrop.x) / width
        let rawBottom = (draft.y + draft.height - currentCrop.y) / height

        let left = min(max(rawLeft, 0), 1)
        let top = min(max(rawTop, 0), 1)
        let right = min(max(rawRight, 0), 1)
        let bottom = min(max(rawBottom, 0), 1)

        return CGRect(
            x: imageFrame.minX + CGFloat(left) * imageFrame.width,
            y: imageFrame.minY + CGFloat(top) * imageFrame.height,
            width: max(0, CGFloat(right - left) * imageFrame.width),
            height: max(0, CGFloat(bottom - top) * imageFrame.height)
        )
    }

    private func cropHandleView(
        handle: CropHandle,
        rect: CGRect,
        imageFrame: CGRect,
        currentCrop: NormalizedRect
    ) -> some View {
        let point = handle.point(in: rect)
        return Circle()
            .fill(AppTheme.accent)
            .frame(width: 10, height: 10)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 1)
            .offset(x: point.x - 5, y: point.y - 5)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if dragBaseCrop == nil {
                            dragBaseCrop = draftCrop ?? currentCrop
                        }
                        guard let base = dragBaseCrop,
                              imageFrame.width > 1,
                              imageFrame.height > 1 else {
                            return
                        }
                        let dx = Double(value.translation.width / imageFrame.width)
                            * currentCrop.width
                        let dy = Double(value.translation.height / imageFrame.height)
                            * currentCrop.height
                        draftCrop = Self.adjustedCrop(
                            base: base,
                            handle: handle,
                            dx: dx,
                            dy: dy
                        )
                    }
                    .onEnded { _ in
                        dragBaseCrop = nil
                    }
            )
            .help(handle.helpText)
    }

    private var cropControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Drag handles to tighten, or nudge an edge to expand.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Spacer()

                Picker("Step", selection: $isFineCropStep) {
                    Text("Coarse 2%").tag(false)
                    Text("Fine 0.5%").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 176)
            }

            HStack(spacing: 12) {
                ForEach(Self.nudgeHandles, id: \.self) { handle in
                    nudgeControl(handle)
                }

                Spacer()

                Button("Reset") {
                    draftCrop = currentCrop
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Apply Crop") {
                    applyDraftCrop()
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .controlSize(.small)
            }
        }
        .padding(.top, 2)
    }

    private func nudgeControl(_ handle: CropHandle) -> some View {
        HStack(spacing: 2) {
            Text(handle.shortLabel)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)

            Button {
                nudge(handle: handle, direction: -1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help(nudgeHelp(handle, direction: -1))

            Button {
                nudge(handle: handle, direction: 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help(nudgeHelp(handle, direction: 1))
        }
    }

    private func nudge(handle: CropHandle, direction: Double) {
        guard let currentCrop else {
            return
        }
        let base = draftCrop ?? currentCrop
        let step = (isFineCropStep ? 0.005 : 0.02) * direction
        let updated = Self.nudgedCrop(base: base, handle: handle, step: step)
        guard updated != base else {
            return
        }
        draftCrop = updated
        state.updateCrop(watcherID, to: updated)
    }

    private func nudgeHelp(_ handle: CropHandle, direction: Double) -> String {
        let expanding: Bool
        switch handle {
        case .top, .left:
            expanding = direction < 0
        default:
            expanding = direction > 0
        }
        return expanding
            ? "Expand \(handle.shortLabel)"
            : "Tighten \(handle.shortLabel)"
    }

    private func toggleCropAdjust() {
        if isAdjustingCrop {
            isAdjustingCrop = false
            draftCrop = nil
            dragBaseCrop = nil
        } else {
            draftCrop = currentCrop
            isAdjustingCrop = true
        }
    }

    private func applyDraftCrop() {
        guard let draft = draftCrop ?? currentCrop else {
            return
        }
        state.updateCrop(watcherID, to: draft)
        draftCrop = draft.clamped
    }

    private static let nudgeHandles: [CropHandle] = [.top, .bottom, .left, .right]

    private static func aspectFitRect(size: CGSize, in bounds: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0,
              bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(
            x: (bounds.width - width) / 2,
            y: (bounds.height - height) / 2,
            width: width,
            height: height
        )
    }

    private static func adjustedCrop(
        base: NormalizedRect,
        handle: CropHandle,
        dx: Double,
        dy: Double
    ) -> NormalizedRect {
        var left = base.x
        var right = base.x + base.width
        var top = base.y
        var bottom = base.y + base.height
        let minimumSize = 0.02

        if handle.movesLeft {
            left = min(max(0, left + dx), right - minimumSize)
        }
        if handle.movesRight {
            right = max(min(1, right + dx), left + minimumSize)
        }
        if handle.movesTop {
            top = min(max(0, top + dy), bottom - minimumSize)
        }
        if handle.movesBottom {
            bottom = max(min(1, bottom + dy), top + minimumSize)
        }

        return NormalizedRect(
            x: left,
            y: top,
            width: right - left,
            height: bottom - top
        ).clamped
    }

    private static func nudgedCrop(
        base: NormalizedRect,
        handle: CropHandle,
        step: Double
    ) -> NormalizedRect {
        var left = base.x
        var right = base.x + base.width
        var top = base.y
        var bottom = base.y + base.height
        let minimumSize = 0.02

        switch handle {
        case .top:
            top = min(max(0, top + step), bottom - minimumSize)
        case .bottom:
            bottom = max(min(1, bottom + step), top + minimumSize)
        case .left:
            left = min(max(0, left + step), right - minimumSize)
        case .right:
            right = max(min(1, right + step), left + minimumSize)
        default:
            break
        }

        return NormalizedRect(
            x: left,
            y: top,
            width: right - left,
            height: bottom - top
        ).clamped
    }

    private var textCard: some View {
        InspectorCard(title: "Recognized Text", systemImage: "text.alignleft") {
            ScrollView {
                Text(display.lastText.isEmpty ? "No OCR text recognized yet." : display.lastText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(display.lastText.isEmpty ? .tertiary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(height: 250)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
        }
    }

    private var historyCard: some View {
        InspectorCard(title: "Change History", systemImage: "clock.arrow.circlepath") {
            if display.history.isEmpty {
                Text("OCR changes will appear here, newest first. SightHook retains the last 20 changes.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(display.history.reversed())) { entry in
                            historyChip(entry)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func historyChip(_ entry: OCRHistoryEntry) -> some View {
        let isSelected = selectedHistory?.id == entry.id
        let snippet = TextNormalizer.snippet(from: entry.text, maxLength: 120)

        return Button {
            selectedHistoryID = entry.id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)

                    if entry.isTriggered {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(AppTheme.triggered)
                    }
                }

                Text(snippet.isEmpty ? "(empty text)" : snippet)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .frame(width: 172, height: 54, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? AppTheme.accent.opacity(0.1) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected ? AppTheme.accent.opacity(0.55) : Color.primary.opacity(0.07),
                        lineWidth: isSelected ? 1.4 : 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

private enum CropHandle: CaseIterable, Hashable {
    case top
    case bottom
    case left
    case right
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var movesLeft: Bool {
        self == .left || self == .topLeft || self == .bottomLeft
    }

    var movesRight: Bool {
        self == .right || self == .topRight || self == .bottomRight
    }

    var movesTop: Bool {
        self == .top || self == .topLeft || self == .topRight
    }

    var movesBottom: Bool {
        self == .bottom || self == .bottomLeft || self == .bottomRight
    }

    var shortLabel: String {
        switch self {
        case .top, .topLeft, .topRight:
            return "Top"
        case .bottom, .bottomLeft, .bottomRight:
            return "Bottom"
        case .left:
            return "Left"
        case .right:
            return "Right"
        }
    }

    var helpText: String {
        switch self {
        case .top:
            return "Drag to move the top edge"
        case .bottom:
            return "Drag to move the bottom edge"
        case .left:
            return "Drag to move the left edge"
        case .right:
            return "Drag to move the right edge"
        case .topLeft:
            return "Drag to move the top-left corner"
        case .topRight:
            return "Drag to move the top-right corner"
        case .bottomLeft:
            return "Drag to move the bottom-left corner"
        case .bottomRight:
            return "Drag to move the bottom-right corner"
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .top:
            return CGPoint(x: rect.midX, y: rect.minY)
        case .bottom:
            return CGPoint(x: rect.midX, y: rect.maxY)
        case .left:
            return CGPoint(x: rect.minX, y: rect.midY)
        case .right:
            return CGPoint(x: rect.maxX, y: rect.midY)
        case .topLeft:
            return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight:
            return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft:
            return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight:
            return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }
}
