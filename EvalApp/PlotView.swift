import Charts
import EvalCore
import SwiftUI

/// A result plotted against a variable of the sheet, against a name that the sheet does
/// not declare, or a function against its parameter. Other results of the same dimension
/// can join it. The sheet is evaluated again for each sample, away from the main thread.
struct PlotView: View {
    let notebook: NotebookStore
    let request: PlotRequest
    /// The window’s: the interval of a declared variable is saved with the sheet, as one undo step.
    var undoManager: UndoManager?
    @Environment(\.dismiss) private var dismiss
    @State private var variableID: UUID
    /// The interval as typed, in the unit of the variable; its bounds may be out of order.
    @State private var lowerBound = -10.0
    @State private var upperBound = 10.0
    /// The part of the interval that a pinch or the buttons show; nil for all of it.
    @State private var zoom: ClosedRange<Double>?
    @State private var zoomAtStart: ClosedRange<Double>?
    /// The other results plotted beside the first one, each in a place of its own: a curve
    /// keeps its color and its stroke when another one is added or removed.
    @State private var companions = [UUID?](repeating: nil, count: CurveStyle.count - 1)
    @State private var plot: SweepPlot?
    @State private var selectedX: Double?
    @AppStorage(AccentSetting.storageKey) private var accent = AccentSetting.orange
    @ScaledMetric(relativeTo: .body) private var chartHeight = 260.0

    init(notebook: NotebookStore, request: PlotRequest, undoManager: UndoManager? = nil) {
        self.notebook = notebook
        self.request = request
        self.undoManager = undoManager
        _variableID = State(initialValue: request.variableLineID ?? UUID())
        if let id = request.variableLineID, let variable = notebook.variablesByLineID[id],
           let range = notebook.adjustmentRange(for: id, variable: variable) {
            _lowerBound = State(initialValue: range.lowerBound)
            _upperBound = State(initialValue: range.upperBound)
        }
    }

    // MARK: What is plotted

    /// The name along the horizontal axis when no line of the sheet declares it: a free
    /// name, or the parameter of a function.
    private var undeclaredName: String? {
        request.freeVariable ?? request.parameter
    }

    private var variable: AdjustableVariable? {
        undeclaredName == nil ? notebook.variablesByLineID[variableID] : nil
    }

    private var variableName: String {
        undeclaredName ?? variable?.name ?? ""
    }

    private var variableUnit: String {
        variable?.unit ?? ""
    }

    private var range: VariableAdjustmentRange? {
        VariableAdjustmentRange(lowerBound: lowerBound, upperBound: upperBound,
                                step: (upperBound - lowerBound) / 100)
    }

    /// The interval shown and sampled, so that zooming in shows more detail.
    private var shownRange: VariableAdjustmentRange? {
        guard let zoom else { return range }
        return VariableAdjustmentRange(lowerBound: zoom.lowerBound, upperBound: zoom.upperBound,
                                       step: (zoom.upperBound - zoom.lowerBound) / 100)
    }

    private var result: EvaluatedLine? {
        notebook.result(for: request.resultLineID)
    }

    /// The lines plotted, by place: the requested one has the first.
    private var plottedLines: [UUID?] {
        let candidates = Set(candidates.map(\.id))
        return [request.resultLineID] + companions.map { $0.flatMap { candidates.contains($0) ? $0 : nil } }
    }

    /// The other lines that can be drawn on the same axes: they vary with the same thing,
    /// and their values have the same dimension.
    private var candidates: [IndexedFormulaLine] {
        guard let result else { return [] }
        return notebook.formulaLines.filter { line in
            guard line.id != request.resultLineID, let other = notebook.result(for: line.id),
                  other.source == line.entry.source else { return false }
            if request.parameter != nil { return VariableSweep.parameter(in: other) != nil }
            if let name = request.freeVariable { return VariableSweep.freeVariable(in: other) == name }
            return other.status == .success && other.quantity != nil
                && other.quantity?.dimension == result.quantity?.dimension
                && (other.kind == .expression || other.kind == .definition)
                && notebook.plotVariables(for: line.id).contains { $0.id == variableID }
        }
    }

    private func name(of lineID: UUID) -> String {
        let source = notebook.lineSource(of: lineID) ?? ""
        let name = notebook.result(for: lineID)?.function?.signature ?? ResultText.declaredName(in: source)
            ?? LineSyntax(source).body.trimmingCharacters(in: .whitespaces)
        return name.count > 24 ? String(name.prefix(24)) + "…" : name
    }

    /// What a new sampling depends on: the axis, the lines, the sheet and the interval.
    private struct SamplingKey: Equatable {
        let variableID: UUID
        let lines: [UUID?]
        let source: String
        let range: VariableAdjustmentRange?
    }

    private var samplingKey: SamplingKey {
        SamplingKey(variableID: variableID, lines: plottedLines, source: notebook.source, range: shownRange)
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            Form {
                if undeclaredName == nil {
                    Section {
                        Picker("Variable", selection: $variableID) {
                            ForEach(notebook.plotVariables(for: request.resultLineID)) { item in
                                Text(item.variable.name).tag(item.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
                Section {
                    chartContent
                    zoomControls
                } footer: {
                    if variable == nil {
                        Text("Touchez le graphique pour lire une valeur, pincez-le pour zoomer. Rien n’est ajouté à la feuille.")
                    } else {
                        Text("Touchez le graphique pour lire une valeur, pincez-le pour zoomer. La ligne pointillée marque la valeur actuelle.")
                    }
                }
                intervalSection
                if !candidates.isEmpty { companionsSection }
                currentValueSection
            }
            .warmPage()
            .navigationTitle(Text("\(name(of: request.resultLineID)) en fonction de \(variableName)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Terminé") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .tint(.primary)
                }
            }
            .task(id: samplingKey) {
                // A ruler or a pinch changes the plot often: sampling waits for a pause.
                if plot != nil {
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                }
                await load()
            }
            .onChange(of: variableID) {
                // Each variable has its own interval.
                zoom = nil
                companions = companions.map { _ in nil }
                guard let variable, let range = notebook.adjustmentRange(for: variableID, variable: variable) else { return }
                lowerBound = range.lowerBound
                upperBound = range.upperBound
            }
        }
    }

    private var intervalSection: some View {
        Section {
            boundField("De", value: $lowerBound)
            boundField("À", value: $upperBound)
        } header: {
            Text("Intervalle de \(variableName)")
        } footer: {
            if range == nil {
                Text("L’intervalle est vide : « De » doit être plus petit que « À ».")
                    .foregroundStyle(.red)
            }
        }
    }

    private func boundField(_ title: LocalizedStringKey, value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                TextField(title, value: Binding { value.wrappedValue } set: { bound in
                    value.wrappedValue = bound
                    zoom = nil
                    saveInterval()
                }, format: .number.precision(.significantDigits(1...12)))
                    .keyboardType(.numbersAndPunctuation)
                    .submitLabel(.done)
                    .multilineTextAlignment(.trailing)
                if !variableUnit.isEmpty {
                    Text(variableUnit)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// The interval of a declared variable stays with the sheet.
    private func saveInterval() {
        guard let variable, let current = notebook.adjustmentRange(for: variableID, variable: variable),
              let range = VariableAdjustmentRange(lowerBound: lowerBound, upperBound: upperBound, step: current.step),
              range != current else { return }
        notebook.recording("Régler le curseur de \(variable.name)", undoManager: undoManager) {
            notebook.setAdjustmentRange(range, for: variableID,
                                        automaticStep: !notebook.manualStepIDs.contains(variableID))
        }
    }

    private var companionsSection: some View {
        Section {
            ForEach(candidates) { line in
                let place = companions.firstIndex(of: line.id)
                let free = companions.firstIndex(of: nil)
                Toggle(name(of: line.id), isOn: Binding {
                    place != nil
                } set: { _ in
                    if let place { companions[place] = nil } else if let free { companions[free] = line.id }
                })
                .disabled(place == nil && free == nil)
            }
        } header: {
            Text("Autres courbes")
        } footer: {
            if candidates.count > companions.count {
                Text("Le graphique montre jusqu’à \(CurveStyle.count) courbes.")
            }
        }
    }

    @ViewBuilder
    private var currentValueSection: some View {
        if let variable, let value = result?.formattedValue {
            Section {
                LabeledContent("\(variable.name) = \(valueText(variable.value, unit: variable.unit))", value: value)
                    .monospacedDigit()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(variable.name) égale \(spokenText(variable.value, unit: variable.unit))")
                    .accessibilityValue(result?.spokenResult ?? value)
            } header: {
                Text("Valeur actuelle")
            }
        }
    }

    // MARK: Zoom

    private var zoomControls: some View {
        HStack {
            Button("Zoom arrière", systemImage: "minus.magnifyingglass") { zoom(by: 0.5) }
                .disabled(zoom == nil)
            Spacer()
            Button("Rétablir l’intervalle", systemImage: "arrow.counterclockwise") { zoom = nil }
                .disabled(zoom == nil)
            Spacer()
            Button("Zoom avant", systemImage: "plus.magnifyingglass") { zoom(by: 2) }
                .disabled(range == nil)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    /// Zooms around the selected value, else around the middle.
    private func zoom(by factor: Double, from start: ClosedRange<Double>? = nil) {
        guard let range, factor.isFinite, factor > 0 else { return }
        let full = range.lowerBound...range.upperBound
        let shown = start ?? zoom ?? full
        let center = selectedX.map { min(max($0, shown.lowerBound), shown.upperBound) }
            ?? (shown.lowerBound + shown.upperBound) / 2
        let lower = center - (center - shown.lowerBound) / factor
        let upper = center + (shown.upperBound - center) / factor
        // Past this, neighbouring samples would be the same number.
        guard upper - lower > 1e-9 * max(abs(lower), abs(upper)) else { return }
        let next = max(lower, full.lowerBound)...min(upper, full.upperBound)
        zoom = next == full ? nil : next
    }

    // MARK: Chart

    @ViewBuilder
    private var chartContent: some View {
        if range == nil {
            ContentUnavailableView("Tracé impossible", systemImage: "chart.xyaxis.line",
                                   description: Text("L’intervalle est vide : « De » doit être plus petit que « À »."))
        } else if let plot, plot.variableID == variableID {
            switch plot.failure {
            case .missingLine:
                ContentUnavailableView("Tracé impossible", systemImage: "chart.xyaxis.line",
                                       description: Text("La ligne du résultat ou celle de la variable n’existe plus, ou la variable n’est plus un nombre réglable."))
            case .undefined:
                ContentUnavailableView("Aucune valeur calculable", systemImage: "chart.xyaxis.line",
                                       description: Text("Le résultat n’est défini pour aucune valeur de l’intervalle du graphique."))
            case nil:
                chart(plot)
            }
        } else {
            ProgressView("Calcul du tracé…")
                .frame(maxWidth: .infinity, minHeight: chartHeight)
        }
    }

    private func chart(_ plot: SweepPlot) -> some View {
        let selected = selectedX.flatMap { plot.selection(near: $0) }
        let xLabel = axisLabel(variableName, unit: variableUnit)
        let yLabel = plot.curves.count == 1 ? axisLabel(plot.curves[0].name, unit: plot.unit) : plot.unit
        let shown = zoom ?? plot.range.lowerBound...plot.range.upperBound
        return Chart {
            ForEach(plot.curves) { curve in
                ForEach(curve.segments) { segment in
                    if segment.points.count == 1, let point = segment.points.first {
                        // An isolated value has no neighbour to join: it is drawn as a point.
                        PointMark(x: .value(xLabel, point.x), y: .value(yLabel, point.y))
                            .symbolSize(20)
                            .foregroundStyle(by: .value("Courbe", curve.name))
                    } else {
                        ForEach(segment.points, id: \.index) { point in
                            LineMark(x: .value(xLabel, point.x), y: .value(yLabel, point.y),
                                     series: .value("Segment", segment.id))
                                .foregroundStyle(by: .value("Courbe", curve.name))
                                .lineStyle(by: .value("Courbe", curve.name))
                        }
                    }
                }
            }
            if let variable, shown.contains(variable.value) {
                RuleMark(x: .value("Valeur actuelle", variable.value))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Valeur actuelle")
                    .accessibilityValue(spokenText(variable.value, unit: variable.unit))
            }
            if let selected {
                RuleMark(x: .value(xLabel, selected.x))
                    .foregroundStyle(.tertiary)
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        selectionLabel(selected, unit: plot.unit)
                    }
                ForEach(selected.values) { value in
                    PointMark(x: .value(xLabel, selected.x), y: .value(yLabel, value.y))
                        .foregroundStyle(by: .value("Courbe", value.name))
                }
            }
        }
        .chartXSelection(value: $selectedX)
        .chartXScale(domain: shown)
        // The automatic domain rounds to its graduations, which may leave most of the height empty.
        .chartYScale(domain: VariableSweep.verticalRange(of: plot.curves.flatMap(\.points)))
        .chartForegroundStyleScale(domain: plot.curves.map(\.name),
                                   range: plot.curves.map { CurveStyle.color($0.place, accent: accent) })
        .chartLineStyleScale(domain: plot.curves.map(\.name), range: plot.curves.map { CurveStyle.stroke($0.place) })
        .chartLegend(plot.curves.count > 1 ? .visible : .hidden)
        .chartXAxisLabel(xLabel)
        .chartYAxisLabel(yLabel)
        .clipped()
        .frame(height: chartHeight)
        .padding(.vertical, 8)
        .gesture(MagnifyGesture()
            .onChanged { value in
                guard let range else { return }
                let start = zoomAtStart ?? zoom ?? range.lowerBound...range.upperBound
                zoomAtStart = start
                zoom(by: value.magnification, from: start)
            }
            .onEnded { _ in zoomAtStart = nil })
    }

    private func selectionLabel(_ selection: SweepPlot.Selection, unit: String) -> some View {
        let lines = selection.values.map { "\($0.name) = \(valueText($0.y, unit: unit))" }
        let spoken = selection.values.map { String(localized: "\($0.name) égale \(spokenText($0.y, unit: unit))") }
        return VStack(alignment: .leading) {
            Text(verbatim: "\(variableName) = \(valueText(selection.x, unit: variableUnit))")
            ForEach(lines, id: \.self) { Text(verbatim: $0) }
        }
        .font(.caption.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([String(localized: "\(variableName) égale \(spokenText(selection.x, unit: variableUnit))")]
                             + spoken).joined(separator: ", "))
        .padding(6)
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
    }

    private func axisLabel(_ name: String, unit: String) -> String {
        unit.isEmpty ? name : "\(name) (\(unit))"
    }

    private func valueText(_ value: Double, unit: String) -> String {
        QuantityFormatter.number(value) + (unit.isEmpty ? "" : (unit == "°" ? "" : " ") + unit)
    }

    private func spokenText(_ value: Double, unit: String) -> String {
        SpokenValue.text(value, unit: unit, fallback: valueText(value, unit: unit))
    }

    // MARK: Sampling

    /// One curve to compute: a line of the sheet, or the function it defines.
    private struct Subject: Sendable {
        let id: UUID
        let place: Int
        let name: String
        let lineIndex: Int
        let function: SheetFunction?
        /// The unit its line asks for with `→`: the values of the first curve are in that of the axis.
        let displayUnit: DisplayUnit?
    }

    private enum Axis: Sendable {
        case line(Int), name(String), parameter
    }

    private func load() async {
        guard let range = shownRange else { return }
        let id = variableID
        let subjects = plottedLines.enumerated().compactMap { place, lineID -> Subject? in
            guard let lineID, let index = notebook.lineIndex(of: lineID) else { return nil }
            let line = notebook.result(for: lineID)
            return Subject(id: lineID, place: place, name: name(of: lineID), lineIndex: index, function: line?.function,
                           displayUnit: line?.displayUnit)
        }
        let axis: Axis? = if request.parameter != nil { .parameter }
            else if let name = request.freeVariable { .name(name) }
            else { notebook.lineIndex(of: variableID).map(Axis.line) }
        guard let axis, subjects.first?.id == request.resultLineID else {
            plot = SweepPlot(variableID: id, range: range, unit: "", curves: [], failure: .missingLine)
            return
        }
        let unit = result?.quantity.map { QuantityFormatter.unitSymbol(for: $0.dimension, in: result?.displayUnit) }
        let sampled = await Self.sample(source: notebook.source, axis: axis, subjects: subjects, range: range, unit: unit)
        guard !Task.isCancelled else { return }
        selectedX = nil
        plot = SweepPlot(variableID: id, range: range, unit: sampled.unit, curves: sampled.curves,
                         failure: sampled.curves.allSatisfy(\.segments.isEmpty) ? .undefined : nil)
    }

    /// Every curve in the unit of the first one: `E1 → kJ` beside `E2` draws both in kJ.
    @concurrent
    private nonisolated static func sample(source: String, axis: Axis, subjects: [Subject], range: VariableAdjustmentRange,
                                           unit: String?) async -> (unit: String, curves: [SweepPlot.Curve]) {
        let axisUnit = subjects.first?.displayUnit
        var names: Set<String> = []
        let curves = subjects.map { subject -> SweepPlot.Curve in
            var points: [SweepPoint] = switch axis {
            case .line(let index):
                VariableSweep.sample(source: source, variableLineIndex: index, resultLineIndex: subject.lineIndex,
                                     range: range, count: 161)
            case .name(let name):
                VariableSweep.sample(source: source, freeVariable: name, resultLineIndex: subject.lineIndex,
                                     range: range, count: 161)
            case .parameter:
                subject.function.map { VariableSweep.sample(source: source, function: $0, range: range, count: 161) } ?? []
            }
            if subject.displayUnit != axisUnit {
                points = points.map { point in
                    let value = subject.displayUnit?.value(of: point.y) ?? point.y
                    return SweepPoint(index: point.index, x: point.x, y: axisUnit?.number(of: value) ?? value)
                }
            }
            // Two lines may show the same text: the legend tells them apart.
            var name = subject.name
            while !names.insert(name).inserted { name += "′" }
            return SweepPlot.Curve(id: subject.id, place: subject.place, name: name, points: points)
        }
        if let unit { return (unit, curves) }
        guard let function = subjects.first?.function else { return ("", curves) }
        return (VariableSweep.unit(source: source, function: function, range: range), curves)
    }
}

/// How the curves of one plot are told apart: by a color and by a stroke, so that color is
/// never the only clue. In this order, neighbouring colors stay distinct with every form of
/// color blindness, on the light and dark rows of a form.
private enum CurveStyle {
    static let count = 4

    static func color(_ place: Int, accent: AccentSetting) -> Color {
        switch (place, accent) {
        case (0, _): accent.color
        case (1, .orange): .blue
        case (1, .blue): Color(.accent)
        case (2, .orange), (3, .blue): Color(.curveGreen)
        default: Color(.curveViolet)
        }
    }

    static func stroke(_ place: Int) -> StrokeStyle {
        let dash: [CGFloat] = switch place {
        case 0: []
        case 1: [8, 4]
        case 2: [2, 3]
        default: [9, 3, 2, 3]
        }
        return StrokeStyle(lineWidth: 2, lineCap: dash.isEmpty ? .round : .butt, lineJoin: .round, dash: dash)
    }
}

/// The samples of the curves of one plot, or why there are none.
private struct SweepPlot: Sendable {
    enum Failure: Sendable {
        case missingLine, undefined
    }

    /// The runs of a curve between its gaps.
    struct Segment: Identifiable, Sendable {
        let id: String
        let points: [SweepPoint]
    }

    struct Curve: Identifiable, Sendable {
        let id: UUID
        /// Its place among the plotted curves, which gives its color and its stroke.
        let place: Int
        let name: String
        let points: [SweepPoint]
        let segments: [Segment]

        init(id: UUID, place: Int, name: String, points: [SweepPoint]) {
            self.id = id
            self.place = place
            self.name = name
            self.points = points
            segments = VariableSweep.segments(points).enumerated().map { Segment(id: "\(id) \($0.offset)", points: $0.element) }
        }
    }

    let variableID: UUID
    let range: VariableAdjustmentRange
    /// The unit of the vertical axis.
    let unit: String
    let curves: [Curve]
    let failure: Failure?

    /// The values of the curves at the sample nearest to a point of the axis.
    struct Selection {
        struct Value: Identifiable {
            let id: UUID
            let name: String
            let y: Double
        }

        let x: Double
        let values: [Value]
    }

    func selection(near x: Double) -> Selection? {
        guard let nearest = curves.flatMap(\.points).min(by: { abs($0.x - x) < abs($1.x - x) }) else { return nil }
        return Selection(x: nearest.x, values: curves.compactMap { curve in
            curve.points.first { $0.index == nearest.index }.map { Selection.Value(id: curve.id, name: curve.name, y: $0.y) }
        })
    }
}
