package com.atom.eval.sheet

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.atom.eval.data.SheetStore
import eval.bridge.ConstantItem
import eval.bridge.DeclaredNames
import eval.bridge.LineMenu
import eval.bridge.LineState
import eval.bridge.PlotInput
import eval.bridge.PlotInterval
import eval.bridge.RulerRange
import eval.bridge.RulerState
import eval.bridge.SheetEditor
import eval.bridge.UnitItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the sheet screen shows, read back from the editor after each change. */
data class SheetUiState(
    val title: String = "",
    val lines: List<LineState> = emptyList(),
    val editingLineId: String? = null,
    val canUndo: Boolean = false,
    val canRedo: Boolean = false,
    val undoActionName: String? = null,
    val redoActionName: String? = null,
    val sheetIssue: String? = null,
    val constants: List<ConstantItem> = emptyList(),
    val symbolUnits: List<UnitItem> = emptyList(),
    /** The names declared in the sheet, for « Insérer ». */
    val declaredNames: List<String> = emptyList(),
    /** The names the sheet gives a meaning to, to draw its formulas: `f(3)` calls a function of the sheet. */
    val names: DeclaredNames? = null,
    /** A message names a line by its number: the numbers then show. */
    val citesLines: Boolean = false,
    /** Shown once an evaluation takes longer than [SheetEditor.progressDelayMillis]. */
    val isEvaluating: Boolean = false,
    /** The ruler open under the sheet, if any. */
    val ruler: RulerState? = null,
    /** A line to scroll to; each request has its own id. */
    val revealRequestId: String? = null,
    val revealLineId: String? = null,
    /** A result announcement for TalkBack, read once after a ruler adjustment; each has its own id. */
    val announcement: Pair<Long, String>? = null,
)

/**
 * One open sheet (iOS NotebookStore, through the bridge's SheetEditor). The editor
 * is used on the main thread only; evaluations run one at a time on a background
 * thread, after a pause in typing, as on iOS.
 */
class SheetViewModel(private val store: SheetStore, val sheetId: String) : ViewModel() {
    private var openEditor: SheetEditor? = null
    /**
     * The editor of the sheet, null while the sheet is deleted. The library closes it with a
     * deletion or a change of language, and opens another one after that.
     */
    private val editor: SheetEditor?
        get() = openEditor?.takeUnless { it.isClosed }
            ?: store.requireLibrary().openEditor(sheetId).also { openEditor = it }
    private val engine = Dispatchers.Default.limitedParallelism(1)
    private val _state = MutableStateFlow(SheetUiState())
    private var evaluation: Job? = null
    private var isEvaluating = false
    private var announcementCount = 0L

    val state: StateFlow<SheetUiState> = _state.asStateFlow()

    init {
        read()
        // The list renames this sheet or brings it back, and Références adds lines to it.
        viewModelScope.launch { store.outsideChanges.drop(1).collect { read() } }
    }

    private fun read() {
        publish()
        scheduleEvaluation()
    }

    // Editing in place

    fun beginEditing(lineId: String) = edit { beginEditing(lineId) }

    fun newLine() = edit { newLine() }

    /** The text of the edited line; a line break splits it, as Return does on iOS. */
    fun updateEditedLine(text: String) = edit { updateEditedLine(text) }

    /** Validates a line that lost its focus, unless another line is edited by now. */
    fun endEditing(lineId: String) {
        if (editor?.editingLineId == lineId) edit { endEditing() }
    }

    // Line actions

    fun removeLine(lineId: String) = edit { removeLine(lineId) }

    fun duplicateLine(lineId: String) = edit { duplicateLine(lineId) }

    fun setDisplayUnit(symbol: String?, lineId: String) = edit { setDisplayUnit(symbol, lineId) }

    fun simplifyLine(lineId: String) = edit { simplifyLine(lineId) }

    /** Moves a line up (-1) or down (+1) among the lines shown. */
    fun moveLine(lineId: String, by: Int) {
        val index = _state.value.lines.indexOfFirst { it.id == lineId }
        val target = index + by
        if (index < 0 || target !in _state.value.lines.indices) return
        // As in a list move, the destination is counted before the line leaves.
        edit { moveLines(listOf(index), if (by > 0) target + 1 else target) }
    }

    fun lineMenu(lineId: String): LineMenu? = editor?.lineMenu(lineId)

    /**
     * Writes the line as a note proposes, or goes to the line it names. Returns the new text of
     * the line when it is being edited, for its field.
     */
    fun applyRemedy(lineId: String, remedyId: String): String? {
        edit { applyRemedy(lineId, remedyId) }
        return _state.value.lines.firstOrNull { it.id == lineId && it.isEditing }?.source
    }

    /** Reads the sheet again, after a setting that changes how results are written. */
    fun refresh() {
        read()
        store.changed()
    }

    /** Lines read by the scanner, below a line (its keyboard stays on the last one) or at the end. */
    fun insertScannedLines(lines: List<String>, afterLineId: String?) {
        if (afterLineId != null && _state.value.lines.any { it.id == afterLineId }) edit { insertLinesAfter(lines, afterLineId) }
        else edit { appendLines(lines) }
    }

    // Rulers

    fun showRuler(lineId: String) = edit { showRuler(lineId) }

    fun hideRuler() = edit { hideRuler() }

    fun beginRulerGesture(lineId: String) = editor?.beginRulerGesture(lineId)

    /** Ends a drag of the ruler; its recalculated results are announced to TalkBack. */
    fun endRulerGesture() = edit { endRulerGestureAnnouncing() }

    fun adjustVariable(lineId: String, value: Double) = edit { adjustVariable(lineId, value, false) }

    fun stepVariable(lineId: String, steps: Int) = edit { stepVariable(lineId, steps) }

    fun setRulerSettings(lineId: String, lower: Double, upper: Double, step: Double, automatic: Boolean): Boolean {
        val saved = editor?.setRulerSettings(lineId, lower, upper, step, automatic) == true
        if (saved) refresh()
        return saved
    }

    fun suggestedRulerSettings(lineId: String): RulerRange? = editor?.suggestedRulerSettings(lineId)

    /** The interval a plot starts with: the one saved for its variable, or −10 to 10 for an undeclared name. */
    fun plotInterval(request: PlotRequest): PlotInterval? = editor?.plotInterval(request.variableLineId)

    /** Keeps the interval of a plot with its declared variable, as the settings of the ruler do. */
    fun setPlotInterval(request: PlotRequest, lower: Double, upper: Double) {
        request.variableLineId?.let { edit { setPlotInterval(it, lower, upper) } }
    }

    /** What the plot of a line needs. */
    fun plotInput(request: PlotRequest, lower: Double, upper: Double): PlotInput? =
        editor?.plotInput(request.resultLineId, request.variableLineId, request.undeclaredName, lower, upper)

    /** What TalkBack announces after an adjustment of the ruler, once the results are in. */
    fun takeAnnouncement(): String? = editor?.takeAnnouncement()

    /** Called by the screen once it has announced [SheetUiState.announcement]. */
    fun clearAnnouncement() {
        _state.update { it.copy(announcement = null) }
    }

    /** « Modifier en texte »: applies the whole sheet as one undo step. */
    fun editAsText(source: String) = edit { editAsText(source) }

    /** A new sheet from an example of the « Nouvelle à partir d’un exemple » menu. */
    fun createSheetFromExample(id: String): String? =
        store.requireLibrary().createSheetFromExample(id).also { store.changed() }

    // Sheet actions

    fun undo() = edit { undo() }

    fun redo() = edit { redo() }

    fun rename(title: String) = edit { rename(title) }

    fun clear() = edit { clear() }

    fun sharedText(includingResults: Boolean): String = editor?.sharedText(includingResults).orEmpty()

    /** The whole sheet as text, for « Modifier en texte ». */
    val source: String get() = editor?.source.orEmpty()

    /** A copy of the sheet, listed first; returns its id. */
    fun duplicateSheet(): String? = store.requireLibrary().duplicateSheet(sheetId).also { store.changed() }

    override fun onCleared() {
        // Leaving the sheet validates the line being edited, as on iOS.
        val editor = openEditor ?: return
        if (editor.editingLineId != null) {
            editor.endEditing()
            store.changed()
        }
    }

    private inline fun edit(change: SheetEditor.() -> Unit) {
        val editor = editor ?: return
        editor.change()
        publish()
        store.changed()
        scheduleEvaluation()
    }

    private fun publish() {
        val editor = editor ?: return
        val reveal = editor.revealRequest
        val names = editor.names
        _state.update {
            it.copy(
                title = editor.title,
                lines = editor.lines(),
                editingLineId = editor.editingLineId,
                canUndo = editor.canUndo,
                canRedo = editor.canRedo,
                undoActionName = editor.undoActionName,
                redoActionName = editor.redoActionName,
                sheetIssue = editor.sheetIssue,
                constants = editor.recognizedConstants(),
                symbolUnits = editor.symbolUnits(),
                declaredNames = editor.declaredNames,
                // The same object while the names are the same, so that formulas are not drawn again.
                names = if (it.names == names) it.names else names,
                citesLines = editor.citesLines,
                ruler = editor.activeRulerLineId?.let(editor::ruler),
                revealRequestId = reveal?.id,
                revealLineId = reveal?.lineId,
            )
        }
    }

    /**
     * Evaluates the latest text: after [SheetEditor.typingDelayMillis] without typing,
     * one evaluation at a time, again at once while the text changed meanwhile.
     */
    private fun scheduleEvaluation() {
        // A running evaluation is followed by another one if the text changed.
        if (isEvaluating || editor?.needsEvaluation != true) return
        evaluation?.cancel()
        evaluation = viewModelScope.launch {
            while (true) {
                // The library may have closed the editor of the evaluation before.
                val editor = editor?.takeIf { it.needsEvaluation } ?: break
                val request = editor.evaluationRequest()
                // A newer change cancels this wait and starts a new one.
                if (request.isDebounced) delay(SheetEditor.typingDelayMillis)
                isEvaluating = true
                val progress = launch {
                    delay(SheetEditor.progressDelayMillis)
                    _state.update { it.copy(isEvaluating = true) }
                }
                val result = try {
                    withContext(engine) { SheetEditor.evaluate(request) }
                } finally {
                    isEvaluating = false
                    progress.cancel()
                }
                _state.update { it.copy(isEvaluating = false) }
                if (editor.applyEvaluation(result, false)) {
                    publish()
                    // The list shows the sheet's first result.
                    store.changed()
                    // A ruler adjustment asks TalkBack to read the new results.
                    editor.takeAnnouncement()?.let { text ->
                        announcementCount += 1
                        _state.update { it.copy(announcement = announcementCount to text) }
                    }
                }
            }
        }
    }
}
