package com.atom.eval.sheet

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.border
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.res.stringResource
import com.atom.eval.R
import com.atom.eval.math.EditCursor
import com.atom.eval.math.MathEditContent
import com.atom.eval.math.cursor
import com.atom.eval.math.tree
import eval.bridge.DeclaredNames
import eval.bridge.LineState
import eval.bridge.MathLineEditor
import kotlinx.coroutines.launch
import kotlin.math.abs

/** Blank characters with a width: deleting one is a backspace, moving over one moves the cursor. */
private const val SENTINEL = ' '
/** Sentinels on each side of the hidden caret: as many steps of a keyboard trackpad each way. */
private const val PADDING = 48
private val FILLER = SENTINEL.toString().repeat(2 * PADDING)

/**
 * The edited line in mathematical notation (iOS MathEditorView): the line is edited as
 * it is shown, `/` making a fraction and `^` an exponent. The keyboard types into a
 * hidden field whose changes become keys of the editor, which then empties it again.
 * The functions of the sheet, in [names], keep their parentheses.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MathEditedLine(line: LineState, names: DeclaredNames?, viewModel: SheetViewModel, field: EditedField, modifier: Modifier = Modifier) {
    // Its cursor stays in place when the phone turns.
    var editor by rememberSaveable(line.id, stateSaver = editorSaver(names)) { mutableStateOf(MathLineEditor(line.source, names)) }
    var revision by remember { mutableIntStateOf(0) }
    val writer = remember(line.id) { LineWriter(line.id, line.source, viewModel) }
    // After a Return, the line below as the next keys write it, until its own field has the keyboard.
    var below by remember(line.id) { mutableStateOf<MathLineEditor?>(null) }
    val hidden = rememberTextFieldState(FILLER, TextRange(PADDING))
    val scope = rememberCoroutineScope()
    val focusRequester = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val tree = remember(editor, revision) { editor.tree() }
    val cursor = remember(editor, revision) { editor.cursor() }
    val spokenFormula = remember(editor, revision) { editor.spokenFormula }

    fun changed(writes: Boolean) {
        if (writes) writer.write((below ?: editor).source)
        revision++
    }

    fun edit(text: String) {
        editor = MathLineEditor(text, names)
        editor.key("end")
        revision++
    }

    fun follow() {
        writer.textFromAbove()?.let(::edit)
    }
    LaunchedEffect(line.source) { follow() }

    // The keyboard bar and the picker of constants type into this editor.
    DisposableEffect(editor) {
        val actions = object : MathActions {
            override fun key(name: String) { if (editor.key(name)) changed(name !in MOVES) }
            override fun type(text: String) { editor.type(text); changed(true) }
            override fun insertName(name: String) { editor.insertName(name); changed(true) }
        }
        field.math = actions
        onDispose { if (field.math === actions) field.math = null }
    }

    /** Puts the cursor at the place touched, and brings back a keyboard that the Back gesture has hidden. */
    fun place(cursor: EditCursor) {
        if (editor.setCursor(cursor.path, cursor.offset)) changed(false)
        focusRequester.requestFocus()
        keyboard?.show()
    }

    /** Typed text and backspaces, taken from the hidden field in the order of the keys. */
    fun keyboardEdit(typed: String, deleted: Int) {
        val edited = below ?: editor
        repeat(deleted) { edited.deleteBackward() }
        if (typed.contains('\n')) {
            // Return validates the line and starts a new one below, still in math.
            edited.type(typed.substringBefore('\n'))
            val rest = typed.substringAfter('\n')
            writer.write(edited.source + "\n" + rest)
            below = MathLineEditor(rest.substringAfterLast('\n'), names).also { it.key("end") }
            revision++
            return
        }
        if (typed.isNotEmpty()) edited.type(typed)
        changed(true)
    }

    // The caret of the hidden field moved, as with the keyboard's trackpad: the cursor follows.
    LaunchedEffect(hidden) {
        snapshotFlow { hidden.selection }.collect { selection ->
            val steps = selection.start - PADDING
            if (steps != 0 && selection.collapsed) {
                repeat(abs(steps)) { editor.key(if (steps < 0) "left" else "right") }
                hidden.edit { this.selection = TextRange(PADDING) }
                changed(false)
            }
        }
    }

    val customActionLabels = listOf(
        "fraction" to stringResource(R.string.insert_fraction),
        "power" to stringResource(R.string.insert_power),
        "radical" to stringResource(R.string.square_root),
        "left" to stringResource(R.string.key_left),
        "right" to stringResource(R.string.key_right),
        "up" to stringResource(R.string.move_up),
        "down" to stringResource(R.string.move_down),
    )
    val colors = MaterialTheme.colorScheme
    Column(modifier) {
        Box(
            Modifier
                .fillMaxWidth()
                .border(2.dp, colors.primary, RoundedCornerShape(4.dp))
                // Beside the formula, the cursor goes to its end.
                .pointerInput(Unit) { detectTapGestures { place(EditCursor(emptyList(), editor.tree().items.size)) } }
                .padding(horizontal = 12.dp, vertical = 6.dp)
                .semantics {
                    contentDescription = spokenFormula
                    stateDescription = editor.cursorDescription
                    onClick { place(editor.cursor()); true }
                    customActions = customActionLabels.map { (key, label) ->
                        CustomAccessibilityAction(label) { field.math?.key(key); true }
                    }
                },
        ) {
            MathEditContent(tree, cursor, onPlace = ::place)
            if (tree.items.isEmpty()) {
                Text(stringResource(R.string.new_line), color = colors.onSurfaceVariant, modifier = Modifier.padding(start = 24.dp, top = 8.dp))
            }
            // The field that has the keyboard, out of sight.
            BasicTextField(
                state = hidden,
                // Each edit is read, then undone, so the field always holds its sentinels.
                inputTransformation = remember {
                    InputTransformation {
                        val changes = changes
                        val typed = StringBuilder()
                        var deleted = 0
                        for (index in 0 until changes.changeCount) {
                            val range = changes.getRange(index)
                            deleted += changes.getOriginalRange(index).length
                            typed.append(asCharSequence().subSequence(range.start, range.end))
                        }
                        revertAllChanges()
                        val text = typed.toString().filter { it != SENTINEL }
                        // Handled after the edit, in the order of the keys.
                        if (text.isNotEmpty() || deleted > 0) scope.launch { keyboardEdit(text, deleted) }
                    }
                },
                lineLimits = TextFieldLineLimits.SingleLine,
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.None,
                    autoCorrectEnabled = false,
                    keyboardType = KeyboardType.Ascii,
                    imeAction = ImeAction.Next,
                ),
                onKeyboardAction = { keyboardEdit("\n", 0) },
                modifier = Modifier
                    .size(1.dp)
                    .alpha(0f)
                    .editsLine(line.id, viewModel, field, focusRequester, onFocus = ::follow)
                    // The arrows of a hardware keyboard move the cursor through the structures.
                    .onPreviewKeyEvent { event ->
                        val key = when (event.key) {
                            Key.DirectionLeft -> "left"
                            Key.DirectionRight -> "right"
                            Key.DirectionUp -> "up"
                            Key.DirectionDown -> "down"
                            Key.MoveHome -> "start"
                            Key.MoveEnd -> "end"
                            else -> return@onPreviewKeyEvent false
                        }
                        if (event.type == KeyEventType.KeyDown && editor.key(key)) changed(false)
                        true
                    },
            )
        }
        if (editor.comment.isNotEmpty() && tree.items.isNotEmpty()) {
            Text(editor.comment.trim(), style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
        }
        if (line.editingNotes.isNotEmpty()) LineNotes(line.editingNotes, Modifier.padding(top = 4.dp))
        LineRemedies(line.editingRemedies) { remedy ->
            // The corrected line replaces the one being edited, with the cursor at its end.
            viewModel.applyRemedy(line.id, remedy.id)?.let(::edit)
        }
    }
}

/** The text of the line and its cursor: the offset, then the path. */
private fun editorSaver(names: DeclaredNames?) = Saver<MathLineEditor, List<Any>>(
    save = { listOf<Any>(it.source, it.cursorOffset) + it.cursorPath },
    restore = { saved ->
        MathLineEditor(saved[0] as String, names).also { it.setCursor(saved.drop(2).map { step -> step as Int }, saved[1] as Int) }
    },
)

/** The moves of the cursor, which change nothing in the line. */
private val MOVES = setOf("left", "right", "up", "down", "start", "end")

/** What the keyboard bar and the picker can do in the math editor. */
interface MathActions {
    fun key(name: String)
    fun type(text: String)
    fun insertName(name: String)
}
