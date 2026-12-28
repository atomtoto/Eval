package com.atom.eval.sheet

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.saveable.rememberSaveable
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.AutoMirrored.Outlined.KeyboardArrowRight
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.AutoFixHigh
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Cancel
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Check
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.CheckCircle
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.ContentCopy
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.ContentPaste
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.ControlPointDuplicate
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Delete
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Edit
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Info
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.KeyboardArrowDown
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.KeyboardArrowUp
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Lightbulb
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Share
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.ShowChart
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Straighten
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Tune
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Warning
import androidx.compose.material3.AssistChip
import androidx.compose.material3.AssistChipDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.atom.eval.R
import com.atom.eval.data.FormulaInputMode
import com.atom.eval.math.FormulaLine
import com.atom.eval.math.Math
import com.atom.eval.math.ValueInteraction
import com.atom.eval.math.formulaAccessoryStyle
import com.atom.eval.ui.TakeKeyboard
import com.atom.eval.ui.WithoutSuggestions
import com.atom.eval.ui.rememberCopyAction
import com.atom.eval.ui.shareText
import eval.bridge.DeclaredNames
import eval.bridge.LineMenu
import eval.bridge.LineNote
import eval.bridge.LineRemedy
import eval.bridge.LineState

/**
 * One line of the sheet (iOS FormulaRowView): the formula with its value at rest,
 * a text field while it is edited, and the menu of the line on a long press. The
 * sheet's [names] give their meaning to its formulas.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SheetLineRow(
    line: LineState,
    showsField: Boolean,
    names: DeclaredNames?,
    viewModel: SheetViewModel,
    isReordering: Boolean,
    isFirst: Boolean,
    isLast: Boolean,
    field: EditedField,
    showsLineNumber: Boolean,
    inputMode: FormulaInputMode,
    onPlot: (PlotRequest) -> Unit,
    modifier: Modifier = Modifier,
) {
    var menu by remember { mutableStateOf<LineMenu?>(null) }
    val actionsLabel = stringResource(R.string.line_actions)
    val showRulerLabel = stringResource(R.string.show_ruler)

    // A blank line being edited has no number yet.
    val number = line.number?.takeIf { showsLineNumber }

    Box(modifier) {
        if (showsField) {
            WithoutSuggestions {
                Row(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
                    number?.let { LineNumber(it, Modifier.padding(top = 20.dp)) }
                    if (inputMode == FormulaInputMode.Math) MathEditedLine(line, names, viewModel, field, Modifier.weight(1f))
                    else EditedLine(line, viewModel, field, Modifier.weight(1f))
                }
            }
        } else {
            ListItem(
                headlineContent = {
                    // One slot for all: a list item would put the number above the baseline of the formula.
                    Row {
                        number?.let { LineNumber(it, Modifier.alignByBaseline()) }
                        Column(Modifier.weight(1f).alignByBaseline()) {
                            // The value of a declared number opens its ruler on a long press.
                            LineText(line, names, if (line.isAdjustable && !isReordering) ValueInteraction(
                                isSelected = line.isRulerOpen,
                                onTap = { viewModel.beginEditing(line.id) },
                                onLongPress = { viewModel.showRuler(line.id) },
                            ) else null)
                            if (line.notes.isNotEmpty()) LineNotes(line.notes)
                            if (!isReordering) LineRemedies(line.remedies) { viewModel.applyRemedy(line.id, it.id) }
                        }
                    }
                },
                trailingContent = if (isReordering) {
                    { ReorderButtons(isFirst, isLast) { viewModel.moveLine(line.id, it) } }
                } else null,
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                modifier = Modifier
                    .combinedClickable(
                        enabled = !isReordering,
                        onLongClickLabel = actionsLabel,
                        onLongClick = { menu = viewModel.lineMenu(line.id) },
                        onClick = { viewModel.beginEditing(line.id) },
                    )
                    // The formula is read as a whole, not symbol by symbol.
                    .clearAndSetSemantics {
                        contentDescription = line.accessibilityLabel
                        line.accessibilityValue?.let { stateDescription = it }
                        customActions = buildList {
                            if (isReordering) return@buildList
                            for (remedy in line.remedies) {
                                add(CustomAccessibilityAction(remedy.spokenTitle) { viewModel.applyRemedy(line.id, remedy.id); true })
                            }
                            if (line.isAdjustable) {
                                add(CustomAccessibilityAction(showRulerLabel) { viewModel.showRuler(line.id); true })
                            }
                        }
                    },
            )
        }
        menu?.let { LineMenuDropdown(it, viewModel, onPlot) { menu = null } }
    }
}

/** The formula, a heading or a note, with the value on the same line when it is shown. */
@Composable
private fun LineText(line: LineState, names: DeclaredNames?, valueInteraction: ValueInteraction? = null) {
    val colors = MaterialTheme.colorScheme
    when {
        line.isHeading -> Text(line.noteText.orEmpty(), style = MaterialTheme.typography.titleMedium)
        line.isComment -> Text(line.noteText.orEmpty(), color = colors.onSurfaceVariant)
        else -> {
            val math = remember(line.source, names) { Math.of(line.source, names) }
            // A value computed for an earlier text stays grayed until the next one.
            val valueColor = if (line.isStale) colors.onSurfaceVariant else colors.primary
            val accessory: (@Composable () -> Unit)? = line.valueLabel?.let { label ->
                { Text(label, style = formulaAccessoryStyle(), color = valueColor) }
            }
            Column {
                if (math != null) {
                    FormulaLine(math, valueInteraction = valueInteraction, accessory = accessory)
                    trailingComment(line.source)?.let {
                        Text(it, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                    }
                } else {
                    // Without notation (a formula being written), the text itself, as on iOS.
                    Text(line.source.trim(), fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodyLarge)
                    accessory?.invoke()
                }
            }
        }
    }
}

/** The number of a line, when « Numéros de ligne » is on or a message names a line by its number. */
@Composable
private fun LineNumber(number: Int, modifier: Modifier = Modifier) {
    Text(
        number.toString(),
        // Formulas start at the same place next to one or two digits.
        modifier = modifier.padding(end = 12.dp).widthIn(min = with(LocalDensity.current) { 15.sp.toDp() }),
        style = MaterialTheme.typography.labelMedium,
        fontFamily = FontFamily.Monospace,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

/** The `# …` or `// …` note that ends a formula line. */
private fun trailingComment(source: String): String? =
    listOf(source.indexOf('#'), source.indexOf("//")).filter { it >= 0 }.minOrNull()?.let { source.substring(it) }

/**
 * The keyboard of the field that edits a line: taken when the field appears, when the picker of the
 * keyboard bar closes and when the phone turns. The line is validated once its field loses it.
 */
@Composable
internal fun Modifier.editsLine(
    lineId: String,
    viewModel: SheetViewModel,
    field: EditedField,
    focusRequester: FocusRequester,
    onFocus: () -> Unit,
): Modifier {
    val activity = LocalActivity.current
    var hadFocus by remember { mutableStateOf(false) }
    TakeKeyboard(focusRequester, isWanted = !field.isPicking)
    fun lostFocus() {
        if (field.focusedLineId == lineId) field.focusedLineId = null
    }
    DisposableEffect(lineId) { onDispose(::lostFocus) }
    return focusRequester(focusRequester).onFocusChanged {
        if (it.isFocused) {
            hadFocus = true
            field.focusedLineId = lineId
            onFocus()
        } else {
            lostFocus()
            if (hadFocus && !field.isPicking && activity?.isChangingConfigurations != true) viewModel.endEditing(lineId)
        }
    }
}

/**
 * Writes the text of a field in the sheet. After a Return the line below is edited, but the keys still come to
 * the field above until the new one has the keyboard: they go to the new line, whose field then shows them.
 */
internal class LineWriter(private val lineId: String, private var written: String, private val viewModel: SheetViewModel) {
    private var editedLineId: String? = lineId

    /** Writes the line being edited; a line break splits it, and the last part is the line edited from then on. */
    fun write(text: String) {
        if (viewModel.state.value.editingLineId != editedLineId) return
        viewModel.updateEditedLine(text)
        written = text
        editedLineId = viewModel.state.value.editingLineId
    }

    /** The text of the line, when the field above has written it since; null when the field already has it. */
    fun textFromAbove(): String? {
        if (editedLineId != lineId) return null
        val text = viewModel.state.value.lines.firstOrNull { it.id == lineId }?.source
        if (text == null || text == written) return null
        written = text
        return text
    }
}

/** The text field of the edited line: Return validates it and starts a new line below. */
@Composable
private fun EditedLine(line: LineState, viewModel: SheetViewModel, field: EditedField, modifier: Modifier = Modifier) {
    // Its caret stays in place when the phone turns.
    val value = rememberSaveable(line.id, stateSaver = TextFieldValue.Saver) {
        mutableStateOf(TextFieldValue(line.source, TextRange(line.source.length)))
    }
    val focusRequester = remember { FocusRequester() }
    val writer = remember(line.id) { LineWriter(line.id, line.source, viewModel) }
    // Where the text of the line now edited starts, once a Return has split this one.
    var start by remember(line.id) { mutableIntStateOf(0) }

    fun change(newValue: TextFieldValue) {
        val isNewText = newValue.text != value.value.text
        value.value = newValue
        if (!isNewText) return
        writer.write(newValue.text.drop(start))
        // The last of the pasted lines is edited.
        start = maxOf(start, newValue.text.lastIndexOf('\n') + 1)
    }

    fun follow() {
        writer.textFromAbove()?.let { if (it != value.value.text) value.value = TextFieldValue(it, TextRange(it.length)) }
    }
    LaunchedEffect(line.source) { follow() }

    // The keyboard bar inserts into this field.
    DisposableEffect(value) {
        field.state = value
        onDispose { if (field.state === value) field.state = null }
    }
    Column(modifier) {
        OutlinedTextField(
            value = value.value,
            onValueChange = ::change,
            singleLine = true,
            placeholder = { Text(stringResource(R.string.new_line)) },
            keyboardOptions = KeyboardOptions(
                capitalization = KeyboardCapitalization.None,
                autoCorrectEnabled = false,
                imeAction = ImeAction.Next,
            ),
            keyboardActions = KeyboardActions(onNext = {
                // Splits the line at the cursor, like Return on iOS.
                val text = value.value.text
                val cursor = maxOf(value.value.selection.end, start)
                writer.write(text.substring(start, cursor) + "\n" + text.substring(cursor))
                start = cursor
            }),
            modifier = Modifier
                .fillMaxWidth()
                .editsLine(line.id, viewModel, field, focusRequester, onFocus = ::follow),
        )
        if (line.editingNotes.isNotEmpty()) LineNotes(line.editingNotes, Modifier.padding(top = 4.dp))
        LineRemedies(line.editingRemedies) { remedy ->
            // The corrected text replaces the one of the field, with the caret at its end.
            viewModel.applyRemedy(line.id, remedy.id)?.let { value.value = TextFieldValue(it, TextRange(it.length)) }
        }
    }
}

/** The lines of text under a formula: its value while it is edited, errors, verdicts and remarks. */
@Composable
internal fun LineNotes(notes: List<LineNote>, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    val success = if (isSystemInDarkTheme()) Color(0xFF81C995) else Color(0xFF1E8E3E)
    // The icons grow with the text, beside its first line.
    val lineHeight = with(LocalDensity.current) { MaterialTheme.typography.bodyMedium.lineHeight.toDp() }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        for (note in notes) {
            val (icon, color) = when (note.style) {
                "value" -> null to colors.primary
                "staleValue", "dimension" -> null to colors.onSurfaceVariant
                "error" -> Icons.Outlined.Warning to colors.error
                "equalityError" -> Icons.Outlined.Cancel to colors.error
                "verified" -> Icons.Outlined.CheckCircle to success
                "advice" -> Icons.Outlined.Lightbulb to colors.tertiary
                "info" -> Icons.Outlined.Info to colors.onSurfaceVariant
                else -> Icons.Outlined.Check to colors.onSurfaceVariant
            }
            Row(
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.Top,
                modifier = Modifier.semantics(mergeDescendants = true) { contentDescription = note.spoken },
            ) {
                icon?.let { Icon(it, contentDescription = null, tint = color, modifier = Modifier.size(lineHeight * 0.8f, lineHeight)) }
                Text(
                    note.text,
                    // Only the icon of a verified equality or of an advice has a color of its own.
                    color = when (note.style) {
                        "verified" -> colors.onSurfaceVariant
                        "advice" -> colors.onSurface
                        else -> color
                    },
                    style = if (note.style == "dimension") MaterialTheme.typography.labelSmall else MaterialTheme.typography.bodyMedium,
                )
            }
        }
    }
}

/** The buttons under the notes of a line: write it another way, or go to a line that they name. */
@Composable
internal fun LineRemedies(remedies: List<LineRemedy>, onApply: (LineRemedy) -> Unit) {
    if (remedies.isEmpty()) return
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (remedy in remedies) {
            val icon = when (remedy.kind) {
                "above" -> Icons.Outlined.KeyboardArrowUp
                "below" -> Icons.Outlined.KeyboardArrowDown
                else -> Icons.Outlined.AutoFixHigh
            }
            AssistChip(
                onClick = { onApply(remedy) },
                label = { Text(remedy.title) },
                leadingIcon = { Icon(icon, contentDescription = null, modifier = Modifier.size(AssistChipDefaults.IconSize)) },
                modifier = Modifier.semantics { contentDescription = remedy.spokenTitle },
            )
        }
    }
}

@Composable
private fun ReorderButtons(isFirst: Boolean, isLast: Boolean, onMove: (Int) -> Unit) {
    Row {
        IconButton(onClick = { onMove(-1) }, enabled = !isFirst) {
            Icon(Icons.Outlined.KeyboardArrowUp, contentDescription = stringResource(R.string.move_up))
        }
        IconButton(onClick = { onMove(1) }, enabled = !isLast) {
            Icon(Icons.Outlined.KeyboardArrowDown, contentDescription = stringResource(R.string.move_down))
        }
    }
}

/** The menu of a line (iOS LineActions), and its « Afficher en » list of units. */
@Composable
private fun LineMenuDropdown(menu: LineMenu, viewModel: SheetViewModel, onPlot: (PlotRequest) -> Unit, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val copy = rememberCopyAction()
    var showsUnits by remember { mutableStateOf(false) }
    var showsPlotVariables by remember { mutableStateOf(false) }

    DropdownMenu(expanded = true, onDismissRequest = onDismiss) {
        if (showsPlotVariables) {
            // « Tracer en fonction de »: the ruler variables the result depends on.
            for (variable in menu.plotVariables) {
                DropdownMenuItem(
                    text = { Text(variable.name) },
                    onClick = { onDismiss(); onPlot(PlotRequest(menu.lineId, variableLineId = variable.lineId)) },
                )
            }
        } else if (showsUnits) {
            // « Unités SI » first, then the units of the same dimension; the current one is checked.
            DropdownMenuItem(
                text = { Text(stringResource(R.string.si_units)) },
                leadingIcon = { if (menu.currentDisplayUnit == null) Icon(Icons.Outlined.Check, contentDescription = null) },
                onClick = { onDismiss(); viewModel.setDisplayUnit(null, menu.lineId) },
            )
            for (unit in menu.displayUnits) {
                DropdownMenuItem(
                    text = { Text(unit) },
                    leadingIcon = { if (menu.currentDisplayUnit == unit) Icon(Icons.Outlined.Check, contentDescription = null) },
                    onClick = { onDismiss(); viewModel.setDisplayUnit(unit, menu.lineId) },
                )
            }
        } else {
            LineActions(
                menu, viewModel, onDismiss,
                onShowUnits = { showsUnits = true },
                onShowPlotVariables = { showsPlotVariables = true },
                onPlot = onPlot,
                copy = copy,
            ) { context.shareText(it) }
        }
    }
}

@Composable
private fun LineActions(
    menu: LineMenu,
    viewModel: SheetViewModel,
    onDismiss: () -> Unit,
    onShowUnits: () -> Unit,
    onShowPlotVariables: () -> Unit,
    onPlot: (PlotRequest) -> Unit,
    copy: (String) -> Unit,
    share: (String) -> Unit,
) {
    @Composable
    fun Item(text: String, icon: ImageVector, detail: String? = null, color: Color? = null, action: () -> Unit) {
        DropdownMenuItem(
            text = {
                Column {
                    Text(text, color = color ?: Color.Unspecified)
                    detail?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                }
            },
            leadingIcon = { Icon(icon, contentDescription = null, tint = color ?: MaterialTheme.colorScheme.onSurfaceVariant) },
            onClick = { onDismiss(); action() },
        )
    }

    // « Simplifier » comes first, with the simpler form, as above the iOS menu.
    menu.simplified?.let { simpler ->
        Item(stringResource(R.string.simplify), Icons.Outlined.AutoFixHigh, detail = simpler) { viewModel.simplifyLine(menu.lineId) }
        HorizontalDivider()
    }
    menu.copyValue?.let { Item(stringResource(R.string.copy_value), Icons.Outlined.ContentCopy) { copy(it) } }
    menu.copyLine?.let { Item(stringResource(R.string.copy_line), Icons.Outlined.ContentPaste) { copy(it) } }
    if (!menu.isComment) Item(stringResource(R.string.copy_formula), Icons.Outlined.ContentCopy) { copy(menu.formula) }
    menu.copyLine?.let { Item(stringResource(R.string.share_result), Icons.Outlined.Share) { share(it) } }
    if (menu.displayUnits.isNotEmpty()) {
        DropdownMenuItem(
            text = { Text(stringResource(R.string.show_in)) },
            leadingIcon = { Icon(Icons.Outlined.Straighten, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant) },
            trailingIcon = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null) },
            onClick = onShowUnits,
        )
    }
    if (menu.plotVariables.isNotEmpty()) {
        DropdownMenuItem(
            text = { Text(stringResource(R.string.plot_against)) },
            leadingIcon = { Icon(Icons.Outlined.ShowChart, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant) },
            trailingIcon = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null) },
            onClick = onShowPlotVariables,
        )
    }
    menu.plotUndeclaredName?.let { name ->
        Item(stringResource(R.string.plot_against_name, name), Icons.Outlined.ShowChart) {
            onPlot(PlotRequest(menu.lineId, undeclaredName = name))
        }
    }
    if (menu.hasRuler) Item(stringResource(R.string.show_ruler), Icons.Outlined.Tune) { viewModel.showRuler(menu.lineId) }
    // A note has no copy or unit items to separate from the editing ones.
    if (!menu.isComment) HorizontalDivider()
    Item(stringResource(R.string.edit), Icons.Outlined.Edit) { viewModel.beginEditing(menu.lineId) }
    Item(stringResource(R.string.duplicate), Icons.Outlined.ControlPointDuplicate) { viewModel.duplicateLine(menu.lineId) }
    Item(stringResource(R.string.delete), Icons.Outlined.Delete, color = MaterialTheme.colorScheme.error) {
        viewModel.removeLine(menu.lineId)
    }
}
