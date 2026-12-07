import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A self-contained SwiftUI editor for automatic question crops.
public struct ExamCropView: View {
    private let initialFile: URL?
    private let revealExportsInFinder: Bool
    @State private var page: ExamCropPage?
    @State private var regions: [ExamRegion] = []
    @State private var selected: UUID?
    @State private var file: URL?
    @State private var isPicking = false
    @State private var isScanning = false
    @State private var isExporting = false
    @State private var message = ""

    public init(initialFile: URL? = nil, revealExportsInFinder: Bool = true) {
        self.initialFile = initialFile
        self.revealExportsInFinder = revealExportsInFinder
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if let page {
                HSplitView {
                    canvas(page)
                        .frame(minWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
                    sidebar(page)
                        .frame(minWidth: 248, idealWidth: 282, maxWidth: 370, maxHeight: .infinity)
                }
            } else {
                initialState
            }
        }
        .frame(minWidth: 820, minHeight: 560)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): scan(url)
            case .failure(let error): message = error.localizedDescription
            }
        }
        .task {
            if file == nil, let initialFile { scan(initialFile) }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.viewfinder")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tint)
            Text("试卷逐题切图").font(.headline)
            if let file {
                Text(file.deletingPathExtension().lastPathComponent)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isScanning { ProgressView().controlSize(.small) }
            if isExporting { ProgressView().controlSize(.small).accessibilityLabel("正在导出 PNG") }
            Button("打开照片", systemImage: "folder") { isPicking = true }
                .disabled(isScanning || isExporting)
            Button("重新识别", systemImage: "arrow.clockwise") {
                if let file { scan(file) }
            }
            .disabled(file == nil || isScanning || isExporting)
            Button("导出 PNG", systemImage: "square.and.arrow.up", action: export)
                .buttonStyle(.borderedProminent)
                .disabled(regions.isEmpty || isScanning || isExporting)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(.bar)
    }

    private var initialState: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.tint)
            Text(isScanning ? "正在识别题号和分栏…" : "打开一张试卷照片")
                .font(.title2.weight(.semibold))
            Text(message.isEmpty ? "自动画出每道题的边框，也可以在导出前拖动调整。" : message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("打开照片") { isPicking = true }
                .buttonStyle(.borderedProminent)
                .disabled(isScanning)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func canvas(_ page: ExamCropPage) -> some View {
        GeometryReader { geometry in
            let available = CGSize(width: max(1, geometry.size.width - 32), height: max(1, geometry.size.height - 32))
            let image = page.previewImage
            let scale = min(available.width / CGFloat(image.width), available.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                ForEach($regions) { $region in
                    let isSelected = selected == region.id
                    ExamCropFrame(bounds: $region.bounds, title: "第 \(region.number) 题",
                                  needsReview: region.needsReview, canvas: size, isSelected: isSelected) {
                        selected = region.id
                    }
                    if let continuation = Binding($region.continuationBounds) {
                        ExamCropFrame(bounds: continuation, title: "第 \(region.number) 题续题",
                                      needsReview: region.needsReview, canvas: size, isSelected: isSelected) {
                            selected = region.id
                        }
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "exam-crop-canvas")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func sidebar(_ page: ExamCropPage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("题框").font(.headline)
                Spacer()
                Button("添加", systemImage: "plus", action: addRegion)
                    .controlSize(.small)
            }
            HStack(spacing: 10) {
                Text("\(regions.count) 道题")
                Text(String(format: "识别 %.2f 秒", page.elapsed))
                let reviewCount = regions.filter(\.needsReview).count
                if reviewCount > 0 { Text("\(reviewCount) 框待确认").foregroundStyle(.orange) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            List(regions, selection: $selected) { region in
                Label {
                    Text(region.continuationBounds == nil ? "第 \(region.number) 题" : "第 \(region.number) 题 · 跨栏")
                } icon: {
                    Image(systemName: region.needsReview ? "exclamationmark.circle" : "viewfinder")
                }
                .tag(region.id)
            }
            .listStyle(.plain)
            .frame(minHeight: 82, idealHeight: 140)

            if let index = regions.firstIndex(where: { $0.id == selected }) {
                let region = regions[index]
                Divider()
                Stepper("题号 \(region.number)", value: $regions[index].number, in: 1...999)
                    .controlSize(.small)
                if let preview = page.preview(region) {
                    Image(decorative: preview, scale: 1)
                        .resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 260)
                }
                HStack {
                    if region.needsReview {
                        Button("确认题框") {
                            if let index = regions.firstIndex(where: { $0.id == region.id }) {
                                regions[index].needsReview = false
                            }
                        }
                    }
                    Spacer()
                    Button("移除此题", systemImage: "trash") {
                        regions.removeAll { $0.id == region.id }
                        selected = regions.first?.id
                    }
                    .labelStyle(.iconOnly)
                    .help("移除此题")
                }
                .controlSize(.small)
                Button(region.continuationBounds == nil ? "添加续题框" : "移除续题框") {
                    updateContinuation(for: region)
                }
                .controlSize(.small)
            }
            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
    }

    private func scan(_ url: URL) {
        guard !isScanning, !isExporting else { return }
        isScanning = true
        message = ""
        Task {
            defer { isScanning = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    return try ExamCropDetector.scan(url)
                }.value
                file = url
                page = result
                regions = result.regions
                selected = result.regions.first?.id
                if regions.isEmpty { message = "未找到题号。可点「添加」画一个题框。" }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func addRegion() {
        let number = (regions.map(\.number).max() ?? 0) + 1
        let region = ExamRegion(number: number, bounds: CGRect(x: 0.16, y: 0.16, width: 0.42, height: 0.28),
                                needsReview: true)
        regions.append(region)
        selected = region.id
    }

    private func updateContinuation(for region: ExamRegion) {
        guard let index = regions.firstIndex(where: { $0.id == region.id }) else { return }
        if regions[index].continuationBounds != nil {
            regions[index].continuationBounds = nil
        } else {
            let x = region.bounds.midX < 0.5 ? 0.54 : 0.10
            regions[index].continuationBounds = CGRect(x: x, y: 0.08, width: 0.36, height: 0.25)
            regions[index].needsReview = true
        }
    }

    private func export() {
        guard let page, let file, !isScanning, !isExporting else { return }
        isExporting = true
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "导出到此处"
        panel.begin { result in
            guard result == .OK, let directory = panel.url else {
                isExporting = false
                return
            }
            let ordered = regions.sorted { $0.number < $1.number }
            let basename = file.deletingPathExtension().lastPathComponent
            Task {
                defer { isExporting = false }
                do {
                    let target = try await Task.detached(priority: .userInitiated) {
                        let accessed = directory.startAccessingSecurityScopedResource()
                        defer { if accessed { directory.stopAccessingSecurityScopedResource() } }
                        return try page.export(ordered, to: directory, basename: basename)
                    }.value
                    message = "已导出 \(ordered.count) 张 PNG 到「\(target.lastPathComponent)」。"
                    if revealExportsInFinder { NSWorkspace.shared.activateFileViewerSelecting([target]) }
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }
}

private struct ExamCropFrame: View {
    @Binding var bounds: CGRect
    let title: String
    let needsReview: Bool
    let canvas: CGSize
    let isSelected: Bool
    let choose: () -> Void
    @State private var dragStart: CGRect?

    var body: some View {
        let width = bounds.width * canvas.width
        let height = bounds.height * canvas.height
        let color = needsReview ? Color.orange : Color.accentColor
        Rectangle()
            .fill(color.opacity(isSelected ? 0.13 : 0.045))
            .overlay(Rectangle().strokeBorder(color, lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
            .gesture(drag())
            .onTapGesture(perform: choose)
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .foregroundStyle(.white)
                    .background(color, in: RoundedRectangle(cornerRadius: 4))
                    .offset(x: 7, y: -15)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                if isSelected { handle(color, leading: true) }
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelected { handle(color, leading: false) }
            }
            .frame(width: width, height: height)
            .position(x: bounds.midX * canvas.width, y: bounds.midY * canvas.height)
    }

    private func handle(_ color: Color, leading: Bool) -> some View {
        Circle().fill(color)
            .overlay(Circle().strokeBorder(.white, lineWidth: 1))
            .frame(width: 14, height: 14)
            .padding(3)
            .contentShape(Rectangle())
            .highPriorityGesture(drag(resizeFromLeading: leading))
    }

    private func drag(resizeFromLeading: Bool? = nil) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("exam-crop-canvas"))
            .onChanged { value in
                if dragStart == nil {
                    choose()
                    dragStart = bounds
                }
                guard let start = dragStart else { return }
                let x = value.translation.width / canvas.width
                let y = value.translation.height / canvas.height
                switch resizeFromLeading {
                case true?:
                    let left = min(start.maxX - 0.035, max(0, start.minX + x))
                    let top = min(start.maxY - 0.035, max(0, start.minY + y))
                    bounds = CGRect(x: left, y: top, width: start.maxX - left, height: start.maxY - top)
                case false?:
                    let right = min(1, max(start.minX + 0.035, start.maxX + x))
                    let bottom = min(1, max(start.minY + 0.035, start.maxY + y))
                    bounds = CGRect(x: start.minX, y: start.minY, width: right - start.minX, height: bottom - start.minY)
                case nil:
                    bounds.origin.x = min(1 - start.width, max(0, start.minX + x))
                    bounds.origin.y = min(1 - start.height, max(0, start.minY + y))
                }
            }
            .onEnded { _ in dragStart = nil }
    }
}
