package com.atom.eval.sheet

import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.atom.eval.R
import com.atom.eval.appSettings
import com.atom.eval.data.FormulaInputMode
import com.atom.eval.help.HelpDialog
import com.atom.eval.scanner.FormulaScanner
import com.atom.eval.settings.SettingsDialog
import com.atom.eval.sheetStore
import com.atom.eval.sheets.ExamplePickerSheet
import com.atom.eval.sheets.RenameSheetDialog
import com.atom.eval.sheets.exampleCategories
import com.atom.eval.ui.BackButton
import com.atom.eval.ui.EmptyState
import com.atom.eval.ui.StayAtTop
import com.atom.eval.ui.SwipeToDelete
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.AutoMirrored.Outlined.Redo
import com.atom.eval.ui.icons.MaterialSymbols.AutoMirrored.Outlined.Undo
import com.atom.eval.ui.icons.MaterialSymbols.Filled.Functions
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Add
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.DocumentScanner
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.MoreVert
import com.atom.eval.ui.isLowWindow
import com.atom.eval.ui.shareText
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest

/**
 * One sheet, in the detail pane of the Calcul tab (iOS NotebookView): its lines with
 * their results, edited in place one at a time.
 *
 * @param sheetId the sheet to show; the caller gives each sheet its own screen.
 * @param onClose returns to the sheet list; null when the list is already beside the sheet.
 * @param onOpenSheet shows another sheet in its place, such as a copy.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SheetScreen(
    sheetId: String,
    onClose: (() -> Unit)?,
    onOpenSheet: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val store = LocalContext.current.sheetStore
    val viewModel = viewModel(key = sheetId) { SheetViewModel(store, sheetId) }
    val state by viewModel.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val focusManager = LocalFocusManager.current
    val listState = rememberLazyListState()
    val field = rememberSaveable(saver = EditedField.Saver) { EditedField() }
    var isReordering by rememberSaveable { mutableStateOf(false) }
    var isRenaming by rememberSaveable { mutableStateOf(false) }
    var confirmsClear by rememberSaveable { mutableStateOf(false) }
    var showsSettings by rememberSaveable { mutableStateOf(false) }
    var showsHelp by rememberSaveable { mutableStateOf(false) }
    var showsTextEditor by rememberSaveable { mutableStateOf(false) }
    var showsExamples by rememberSaveable { mutableStateOf(false) }
    var plot by rememberSaveable(stateSaver = PlotRequest.Saver) { mutableStateOf(null) }
    // The scanner, and the line below which its lines go (the end of the sheet for null).
    var scansAfter by rememberSaveable { mutableStateOf<String?>(null) }
    var isScanning by rememberSaveable { mutableStateOf(false) }
    val settings = context.appSettings
    val alwaysShowsLineNumbers by settings.lineNumbers.collectAsStateWithLifecycle()
    // Also while a message names a line by its number.
    val showsLineNumbers = alwaysShowsLineNumbers || state.citesLines
    val inputMode by settings.inputMode.collectAsStateWithLifecycle()
    val significantDigits by settings.significantDigits.collectAsStateWithLifecycle()
    // Results are written again with the number of digits chosen in « Réglages ».
    LaunchedEffect(significantDigits) { viewModel.refresh() }
    val subject = stringResource(R.string.sheet_subject)
    // The issue of the whole sheet, when there is one, comes before the lines.
    val firstLineItem = if (state.sheetIssue != null) 1 else 0
    StayAtTop(listState, state.sheetIssue ?: state.lines.firstOrNull()?.id)
    // As on iOS, the « Nouvelle ligne » row stands in for a blank last line being edited,
    // whose field shows the same placeholder in the same place.
    val lastLine = state.lines.lastOrNull()
    val showsNewLineRow = !isReordering &&
        !(lastLine != null && lastLine.isEditing && lastLine.source.isBlank())

    val isTyping = state.editingLineId != null && !isReordering
    // In a low window, the line being edited keeps the little room that the keyboard leaves.
    val isCramped = isTyping && isLowWindow()
    val barMargin = if (isCramped) 4.dp else 10.dp

    // Leaving the sheet validates the line being edited, as on iOS. Turning the phone does not.
    val activity = LocalActivity.current
    DisposableEffect(viewModel) {
        onDispose { if (activity?.isChangingConfigurations != true) state.editingLineId?.let(viewModel::endEditing) }
    }

    // A line just added, moved or edited comes into view if it is not; the focused field
    // then stays above the keyboard by itself.
    LaunchedEffect(state.editingLineId, state.revealRequestId) {
        val lineId = state.editingLineId ?: state.revealLineId ?: return@LaunchedEffect
        val index = state.lines.indexOfFirst { it.id == lineId }
        if (index >= 0) listState.reveal(firstLineItem + index)
    }
    // The errors that come under other lines while one is typed push it down: it comes back.
    val messages = remember(state.lines) { state.lines.map { line -> if (line.isEditing) emptyList() else line.notes.map { it.text } } }
    LaunchedEffect(messages) {
        val index = state.lines.indexOfFirst { it.isEditing }
        if (index >= 0) listState.reveal(firstLineItem + index)
    }
    // The line of an open ruler stays in view above it.
    LaunchedEffect(state.ruler?.lineId) {
        val lineId = state.ruler?.lineId ?: return@LaunchedEffect
        val index = state.lines.indexOfFirst { it.id == lineId }
        if (index >= 0) listState.reveal(firstLineItem + index)
    }

    Scaffold(
        modifier = modifier,
        topBar = {
            if (!isCramped) TopAppBar(
                title = {
                    Text(
                        state.title,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable(onClickLabel = stringResource(R.string.rename)) { isRenaming = true },
                    )
                },
                navigationIcon = { onClose?.let { BackButton(it) } },
                actions = {
                    if (isReordering) {
                        TextButton(onClick = { isReordering = false }) { Text(stringResource(R.string.done)) }
                    } else {
                        UndoButtons(state, viewModel)
                        SheetMenu(
                            canUndo = state.canUndo,
                            canRedo = state.canRedo,
                            undoName = state.undoActionName,
                            redoName = state.redoActionName,
                            onUndo = viewModel::undo,
                            onRedo = viewModel::redo,
                            onRename = { isRenaming = true },
                            onDuplicate = { viewModel.duplicateSheet()?.let(onOpenSheet) },
                            onShare = { results -> context.shareText(viewModel.sharedText(results), state.title, subject) },
                            onReorder = { isReordering = true },
                            onClear = { confirmsClear = true },
                            onEditAsText = { showsTextEditor = true },
                            onExamples = { showsExamples = true },
                            onSettings = { showsSettings = true },
                            onScan = {
                                scansAfter = null
                                isScanning = true
                            },
                            onHelp = { showsHelp = true },
                        )
                    }
                },
            )
        },
        floatingActionButton = {
            // While a line is edited, Return adds the next one; the ruler needs the room of the results.
            if (state.editingLineId == null && !isReordering && state.ruler == null) {
                AddLineButton(
                    onAdd = viewModel::newLine,
                    onScan = {
                        scansAfter = null
                        isScanning = true
                    },
                )
            }
        },
        bottomBar = { state.ruler?.let { RulerPanel(it, viewModel, onDismiss = viewModel::hideRuler) } },
    ) { padding ->
        Box(
            Modifier
                .fillMaxSize()
                .padding(padding)
                .consumeWindowInsets(padding)
                .imePadding()
                // A tap outside the lines validates the edited one, as on iOS.
                .pointerInput(Unit) { detectTapGestures { focusManager.clearFocus() } },
        ) {
            if (state.lines.isEmpty() && state.sheetIssue == null) {
                EmptyState(
                    icon = Icons.Filled.Functions,
                    title = stringResource(R.string.empty_sheet),
                    message = stringResource(R.string.empty_sheet_message),
                ) {
                    Button(onClick = viewModel::newLine) { Text(stringResource(R.string.add_formula)) }
                    TextButton(onClick = { showsExamples = true }) { Text(stringResource(R.string.start_from_example)) }
                }
            }
            // Room at the end for the floating button. While a line is edited, the list ends
            // above the keyboard bar, so the field it keeps in view is never under the bar.
            else LazyColumn(
                Modifier.fillMaxSize().padding(bottom = if (isTyping) 52.dp + barMargin * 2 else 0.dp),
                state = listState,
                contentPadding = PaddingValues(bottom = if (isTyping) 8.dp else 88.dp),
            ) {
                state.sheetIssue?.let { issue ->
                    item(key = "issue") {
                        Text(
                            issue,
                            color = MaterialTheme.colorScheme.error,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                        )
                    }
                }
                itemsIndexed(state.lines, key = { _, line -> line.id }) { index, line ->
                    // A swipe towards the start deletes the line, as on iOS.
                    SwipeToDelete(onDelete = { viewModel.removeLine(line.id) }, enabled = !line.isEditing && !isReordering) {
                        Column(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.background)) {
                            SheetLineRow(
                                line = line,
                                // The keyboard goes from field to field: without one in between, it would lose keys.
                                showsField = line.isEditing || (state.editingLineId != null && field.focusedLineId == line.id),
                                names = state.names,
                                viewModel = viewModel,
                                isReordering = isReordering,
                                isFirst = index == 0,
                                isLast = index == state.lines.lastIndex,
                                field = field,
                                showsLineNumber = showsLineNumbers,
                                inputMode = inputMode,
                                onPlot = { plot = it },
                            )
                        }
                    }
                }
                if (showsNewLineRow) {
                    item(key = "new-line") {
                        ListItem(
                            headlineContent = { Text(stringResource(R.string.new_line), color = MaterialTheme.colorScheme.primary) },
                            leadingContent = { Icon(Icons.Outlined.Add, contentDescription = null, tint = MaterialTheme.colorScheme.primary) },
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                            modifier = Modifier.clickable(onClick = viewModel::newLine),
                        )
                    }
                }
                if (state.constants.isNotEmpty()) {
                    item(key = "constants") { SectionHeader(stringResource(R.string.recognized_constants)) }
                    items(state.constants, key = { "constant-" + it.id }) { constant ->
                        ListItem(
                            headlineContent = { Text("${constant.symbol} = ${constant.valueText}") },
                            supportingContent = { Text(constant.name) },
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                        )
                    }
                }
                if (state.symbolUnits.isNotEmpty()) {
                    item(key = "units") { SectionHeader(stringResource(R.string.symbols_read_as_units)) }
                    items(state.symbolUnits, key = { "unit-" + it.symbol }) { unit ->
                        ListItem(
                            headlineContent = { Text("${unit.symbol} = ${unit.valueText}") },
                            supportingContent = { Text(unit.name) },
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                        )
                    }
                    item(key = "units-footer") {
                        Text(
                            stringResource(R.string.symbols_read_as_units_footer),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                        )
                    }
                }
            }
            if (isTyping) {
                KeyboardBar(
                    variableNames = state.declaredNames,
                    math = if (inputMode == FormulaInputMode.Math) field.math else null,
                    onInsert = { kind, value -> field.insert(kind, value)?.let(viewModel::updateEditedLine) },
                    onShowReferences = { field.isPicking = true },
                    onScan = {
                        scansAfter = state.editingLineId
                        isScanning = true
                    },
                    onDone = { focusManager.clearFocus() },
                    modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = barMargin),
                )
            }
            // An evaluation that takes a while shows its progress, as on iOS.
            AnimatedVisibility(state.isEvaluating, modifier = Modifier.align(Alignment.TopCenter)) {
                LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        }
    }

    if (field.isPicking) {
        SymbolPicker(
            sheet = viewModel.source,
            onPick = { kind, value ->
                val math = field.math
                if (inputMode == FormulaInputMode.Math && math != null) {
                    if (kind == "unit") math.type(" $value") else math.insertName(value)
                } else {
                    field.insert(kind, value)?.let(viewModel::updateEditedLine)
                }
                field.isPicking = false
            },
            onDismiss = { field.isPicking = false },
        )
    }
    if (showsSettings) SettingsDialog { showsSettings = false }
    if (showsHelp) HelpDialog { showsHelp = false }
    if (showsTextEditor) {
        TextSheetEditorDialog(
            source = viewModel.source,
            declaredNames = state.declaredNames,
            onApply = { text -> viewModel.editAsText(text); showsTextEditor = false },
            onDismiss = { showsTextEditor = false },
        )
    }
    if (showsExamples) {
        // As in the list's button, an example opens in a new sheet.
        val categories = remember { exampleCategories() }
        ExamplePickerSheet(
            categories = categories,
            onChoose = { exampleId ->
                showsExamples = false
                viewModel.createSheetFromExample(exampleId)?.let(onOpenSheet)
            },
            onDismiss = { showsExamples = false },
        )
    }
    // A ruler adjustment asks TalkBack to read the recalculated results.
    val view = LocalView.current
    LaunchedEffect(state.announcement) {
        val announcement = state.announcement ?: return@LaunchedEffect
        view.announceForAccessibility(announcement.second)
        viewModel.clearAnnouncement()
    }
    // After a relaunch, the line of the plot may be gone.
    plot?.takeIf { request -> state.lines.any { it.id == request.resultLineId } }
        ?.let { PlotDialog(it, viewModel) { plot = null } }
    if (isScanning) {
        FormulaScanner(
            sheet = viewModel.source,
            onLines = { lines ->
                isScanning = false
                viewModel.insertScannedLines(lines, scansAfter)
            },
            onDismiss = { isScanning = false },
        )
    }
    if (isRenaming) {
        RenameSheetDialog(
            currentTitle = state.title,
            onRename = { viewModel.rename(it); isRenaming = false },
            onDismiss = { isRenaming = false },
        )
    }
    if (confirmsClear) {
        AlertDialog(
            onDismissRequest = { confirmsClear = false },
            title = { Text(stringResource(R.string.clear_sheet_title)) },
            text = { Text(stringResource(R.string.clear_sheet_message)) },
            confirmButton = {
                TextButton(onClick = { viewModel.clear(); confirmsClear = false }) {
                    Text(stringResource(R.string.clear), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmsClear = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

/** Undo and Redo, named after the step they undo or redo, as « Annuler Modifier la ligne ». */
@Composable
private fun UndoButtons(state: SheetUiState, viewModel: SheetViewModel) {
    val undo = state.undoActionName?.let { stringResource(R.string.undo_action, it) } ?: stringResource(R.string.undo)
    val redo = state.redoActionName?.let { stringResource(R.string.redo_action, it) } ?: stringResource(R.string.redo)
    IconButton(onClick = viewModel::undo, enabled = state.canUndo) {
        Icon(Icons.AutoMirrored.Outlined.Undo, contentDescription = undo)
    }
    IconButton(onClick = viewModel::redo, enabled = state.canRedo) {
        Icon(Icons.AutoMirrored.Outlined.Redo, contentDescription = redo)
    }
}

/** « Actions de la feuille », as the iOS menu of NotebookView. */
@Composable
private fun SheetMenu(
    canUndo: Boolean,
    canRedo: Boolean,
    undoName: String?,
    redoName: String?,
    onUndo: () -> Unit,
    onRedo: () -> Unit,
    onRename: () -> Unit,
    onDuplicate: () -> Unit,
    onShare: (includingResults: Boolean) -> Unit,
    onReorder: () -> Unit,
    onClear: () -> Unit,
    onEditAsText: () -> Unit,
    onExamples: () -> Unit,
    onSettings: () -> Unit,
    onScan: () -> Unit,
    onHelp: () -> Unit,
) {
    var isExpanded by rememberSaveable { mutableStateOf(false) }
    Box {
        IconButton(onClick = { isExpanded = true }) {
            Icon(Icons.Outlined.MoreVert, contentDescription = stringResource(R.string.sheet_more_actions))
        }
        DropdownMenu(expanded = isExpanded, onDismissRequest = { isExpanded = false }) {
            @Composable
            fun Item(text: Int, arg: String? = null, enabled: Boolean = true, action: () -> Unit) =
                DropdownMenuItem(
                    text = { Text(if (arg != null) stringResource(text, arg) else stringResource(text)) },
                    enabled = enabled,
                    onClick = { isExpanded = false; action() },
                )

            // Annuler and Rétablir, named after the step they undo or redo.
            Item(if (undoName != null) R.string.undo_action else R.string.undo, arg = undoName, enabled = canUndo) { onUndo() }
            Item(if (redoName != null) R.string.redo_action else R.string.redo, arg = redoName, enabled = canRedo) { onRedo() }
            HorizontalDivider()
            Item(R.string.scan_formula) { onScan() }
            Item(R.string.edit_as_text) { onEditAsText() }
            Item(R.string.new_from_example) { onExamples() }
            Item(R.string.rename) { onRename() }
            Item(R.string.duplicate) { onDuplicate() }
            Item(R.string.share_sheet) { onShare(true) }
            Item(R.string.share_without_results) { onShare(false) }
            HorizontalDivider()
            Item(R.string.reorder) { onReorder() }
            Item(R.string.clear_sheet) { onClear() }
            HorizontalDivider()
            Item(R.string.settings) { onSettings() }
            Item(R.string.help) { onHelp() }
        }
    }
}

/** Adds a line; a long press offers the scanner, as the + of iOS does. */
@Composable
private fun AddLineButton(onAdd: () -> Unit, onScan: () -> Unit) {
    var showsMenu by rememberSaveable { mutableStateOf(false) }
    var isLongPress by remember { mutableStateOf(false) }
    val interactions = remember { MutableInteractionSource() }
    val longPressMillis = LocalViewConfiguration.current.longPressTimeoutMillis
    val haptics = LocalHapticFeedback.current
    val scanLabel = stringResource(R.string.scan_formula)
    // The button of Material only knows taps, whose release it also reports after a long press.
    LaunchedEffect(interactions) {
        interactions.interactions.collectLatest { interaction ->
            if (interaction !is PressInteraction.Press) return@collectLatest
            isLongPress = false
            delay(longPressMillis)
            isLongPress = true
            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            showsMenu = true
        }
    }
    Box {
        FloatingActionButton(
            onClick = { if (isLongPress) isLongPress = false else onAdd() },
            interactionSource = interactions,
            modifier = Modifier.semantics { onLongClick(scanLabel) { showsMenu = true; true } },
        ) {
            Icon(Icons.Outlined.Add, contentDescription = stringResource(R.string.add_line))
        }
        DropdownMenu(expanded = showsMenu, onDismissRequest = { showsMenu = false }) {
            DropdownMenuItem(
                text = { Text(scanLabel) },
                leadingIcon = { Icon(Icons.Outlined.DocumentScanner, contentDescription = null) },
                onClick = { showsMenu = false; onScan() },
            )
        }
    }
}

/** Scrolls to an item that is not entirely on screen. */
private suspend fun LazyListState.reveal(index: Int) {
    // Once the lines have moved, and the ruler has taken its room.
    withFrameNanos {}
    val shown = layoutInfo.visibleItemsInfo.firstOrNull { it.index == index }
    val hidden = shown?.let { it.offset + it.size - layoutInfo.viewportEndOffset } ?: 0
    when {
        shown == null || shown.offset < 0 || hidden > shown.offset -> animateScrollToItem(index)
        // The lines above stay in sight.
        hidden > 0 -> animateScrollBy(hidden.toFloat())
    }
}

@Composable
private fun SectionHeader(title: String) {
    Text(
        title,
        style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 24.dp, bottom = 4.dp),
    )
}
