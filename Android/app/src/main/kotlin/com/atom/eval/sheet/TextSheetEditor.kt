package com.atom.eval.sheet

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import com.atom.eval.R
import com.atom.eval.ui.FullScreenDialog
import com.atom.eval.ui.WithoutSuggestions
import com.atom.eval.ui.isLowWindow

/**
 * « Modifier en texte »: the whole sheet in one multiline field (iOS TextSheetEditor).
 * Terminé applies the text as one undo step; Annuler and Back leave the sheet as it was,
 * after a question when the text was changed. The keyboard bar inserts at the caret, as
 * while a line is edited.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TextSheetEditorDialog(
    source: String,
    declaredNames: List<String>,
    onApply: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    // The text of the sheet when the editor opened, to know whether it was changed.
    val original = rememberSaveable { source }
    val field = remember { EditedField() }
    // Kept when the screen turns, or while another app is in front.
    val state = rememberSaveable(stateSaver = TextFieldValue.Saver) { mutableStateOf(TextFieldValue(source, TextRange(source.length))) }
    field.state = state
    val focusRequester = remember { FocusRequester() }
    var isFocused by remember { mutableStateOf(true) }
    // Until its button hides the keyboard, the field takes it back after a turn of the screen or the choice of a symbol.
    var keepsKeyboard by rememberSaveable { mutableStateOf(true) }
    var isPicking by rememberSaveable { mutableStateOf(false) }
    var confirmsDiscard by rememberSaveable { mutableStateOf(false) }

    fun cancel() {
        if (state.value.text == original) onDismiss() else confirmsDiscard = true
    }

    // In a low window, the text keeps the little room that the keyboard leaves.
    val isCramped = isFocused && isLowWindow()

    FullScreenDialog(onDismissRequest = ::cancel) {
        // Those of the dialog, which has its own window.
        val focusManager = LocalFocusManager.current
        val keyboard = LocalSoftwareKeyboardController.current
        val isWindowFocused = LocalWindowInfo.current.isWindowFocused
        LaunchedEffect(isWindowFocused) {
            if (isWindowFocused && keepsKeyboard) {
                focusRequester.requestFocus()
                keyboard?.show()
            }
        }

        Scaffold(
            topBar = {
                if (!isCramped) TopAppBar(
                    title = { Text(stringResource(R.string.text_editor_title)) },
                    navigationIcon = {
                        TextButton(onClick = ::cancel) { Text(stringResource(R.string.cancel)) }
                    },
                    actions = {
                        TextButton(onClick = { onApply(state.value.text) }) {
                            Text(stringResource(R.string.done), color = MaterialTheme.colorScheme.primary)
                        }
                    },
                )
            },
        ) { padding ->
            Column(Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).imePadding()) {
                WithoutSuggestions {
                    OutlinedTextField(
                        value = state.value,
                        onValueChange = { state.value = it },
                        label = { Text(stringResource(R.string.text_editor_field)) },
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp)
                            .weight(1f)
                            .focusRequester(focusRequester)
                            .onFocusChanged {
                                isFocused = it.isFocused
                                if (it.isFocused) keepsKeyboard = true
                            },
                        textStyle = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace),
                        keyboardOptions = KeyboardOptions(
                            capitalization = KeyboardCapitalization.None,
                            autoCorrectEnabled = false,
                        ),
                    )
                }
                if (!isCramped) Text(
                    stringResource(R.string.text_editor_footer),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                )
                if (isFocused) {
                    KeyboardBar(
                        variableNames = declaredNames,
                        math = null,
                        onInsert = { kind, value -> field.insert(kind, value) },
                        onShowReferences = { isPicking = true },
                        onScan = null,
                        onDone = {
                            keepsKeyboard = false
                            focusManager.clearFocus()
                        },
                        modifier = Modifier.align(Alignment.CenterHorizontally).padding(bottom = 10.dp),
                        onlyHidesKeyboard = true,
                    )
                }
            }
        }
    }

    if (isPicking) {
        SymbolPicker(
            sheet = state.value.text,
            onPick = { kind, value ->
                field.insert(kind, value)
                isPicking = false
            },
            onDismiss = { isPicking = false },
        )
    }

    if (confirmsDiscard) {
        AlertDialog(
            onDismissRequest = { confirmsDiscard = false },
            title = { Text(stringResource(R.string.discard_changes_title)) },
            confirmButton = {
                TextButton(onClick = onDismiss) {
                    Text(stringResource(R.string.discard_changes), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmsDiscard = false }) { Text(stringResource(R.string.keep_editing)) }
            },
        )
    }
}
