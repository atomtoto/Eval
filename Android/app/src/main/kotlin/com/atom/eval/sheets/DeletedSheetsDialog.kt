package com.atom.eval.sheets

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.atom.eval.R
import com.atom.eval.ui.BackButton
import com.atom.eval.ui.EmptyState
import com.atom.eval.ui.FullScreenDialog
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Close
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Delete
import kotlinx.coroutines.launch

/** What is about to be removed for good: one sheet, or all of them. */
private const val ALL = "all"

/**
 * « Supprimées récemment » (iOS DeletedSheetsView): the sheets deleted in the last 30
 * days, to read, to restore or to remove for good.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DeletedSheetsDialog(viewModel: SheetListViewModel, onDismiss: () -> Unit) {
    val sheets by viewModel.deletedSheets.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val snackbarHostState = remember { SnackbarHostState() }
    // The sheet being read, and what the question of the deletion is about.
    var openId by rememberSaveable { mutableStateOf<String?>(null) }
    var removal by rememberSaveable { mutableStateOf<String?>(null) }
    val open = sheets.firstOrNull { it.id == openId }
    val restored = stringResource(R.string.sheet_restored)

    fun restore(id: String) {
        openId = null
        if (viewModel.restoreDeletedSheet(id) != null) scope.launch { snackbarHostState.showSnackbar(restored) }
    }

    FullScreenDialog(onDismissRequest = { if (open != null) openId = null else onDismiss() }) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = {
                        Text(open?.title ?: stringResource(R.string.recently_deleted), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    },
                    navigationIcon = {
                        if (open != null) {
                            BackButton { openId = null }
                        } else {
                            IconButton(onClick = onDismiss) {
                                Icon(Icons.Outlined.Close, contentDescription = stringResource(R.string.close))
                            }
                        }
                    },
                    actions = {
                        if (open != null) {
                            TextButton(onClick = { restore(open.id) }) { Text(stringResource(R.string.restore)) }
                            IconButton(onClick = { removal = open.id }) {
                                Icon(Icons.Outlined.Delete, contentDescription = stringResource(R.string.delete_permanently))
                            }
                        }
                    },
                )
            },
            snackbarHost = { SnackbarHost(snackbarHostState) },
        ) { padding ->
            when {
                open != null -> SelectionContainer(Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState())) {
                    Text(
                        open.source,
                        style = MaterialTheme.typography.bodyLarge,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.padding(16.dp),
                    )
                }
                sheets.isEmpty() -> EmptyState(
                    icon = Icons.Outlined.Delete,
                    title = stringResource(R.string.no_deleted_sheet),
                    message = stringResource(R.string.no_deleted_sheet_message),
                    modifier = Modifier.padding(padding),
                )
                else -> LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
                    // As in the trash of Gmail: how long it keeps the sheets, and the button that empties it.
                    item(key = "about") {
                        Column(Modifier.padding(bottom = 8.dp)) {
                            Text(
                                stringResource(R.string.deleted_sheets_about),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(horizontal = 16.dp),
                            )
                            TextButton(onClick = { removal = ALL }, modifier = Modifier.padding(horizontal = 4.dp)) {
                                Text(stringResource(R.string.delete_all))
                            }
                        }
                    }
                    items(sheets, key = { it.id }) { sheet ->
                        ListItem(
                            headlineContent = { Text(sheet.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                            supportingContent = {
                                Text(pluralStringResource(R.plurals.days_left, sheet.remainingDays, sheet.remainingDays))
                            },
                            trailingContent = {
                                TextButton(onClick = { restore(sheet.id) }) { Text(stringResource(R.string.restore)) }
                            },
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                            modifier = Modifier.animateItem().clickable { openId = sheet.id },
                        )
                    }
                }
            }
        }
    }

    removal?.let { target ->
        val count = if (target == ALL) sheets.size else 1
        AlertDialog(
            onDismissRequest = { removal = null },
            title = { Text(stringResource(R.string.delete_permanently_title)) },
            text = { Text(pluralStringResource(R.plurals.delete_permanently_message, count, count)) },
            confirmButton = {
                TextButton(onClick = {
                    if (target == ALL) viewModel.removeAllDeletedSheets() else viewModel.removeDeletedSheet(target)
                    removal = null
                    openId = null
                }) { Text(stringResource(R.string.delete), color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { removal = null }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}
