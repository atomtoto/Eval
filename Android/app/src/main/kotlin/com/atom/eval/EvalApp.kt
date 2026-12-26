package com.atom.eval

import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.AutoMirrored.Filled.MenuBook
import com.atom.eval.ui.icons.MaterialSymbols.AutoMirrored.Outlined.MenuBook
import com.atom.eval.ui.icons.MaterialSymbols.Filled.Functions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteItem
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteScaffold
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteScaffoldDefaults
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteType
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.atom.eval.data.StorageProblem
import com.atom.eval.references.ReferenceScreen
import com.atom.eval.sheets.CalculationScreen

private enum class EvalTab { Calculation, References }

/** The two tabs of the app, as on iOS: a bottom bar on phones, a rail on larger screens. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EvalApp() {
    val store = LocalContext.current.sheetStore
    val storageProblem by store.storageProblem.collectAsStateWithLifecycle()
    var tab by rememberSaveable { mutableStateOf(EvalTab.Calculation) }
    // Each tab keeps its scroll positions and open panes while the other one shows.
    val tabStates = rememberSaveableStateHolder()
    val defaultType = NavigationSuiteScaffoldDefaults.navigationSuiteType(currentWindowAdaptiveInfo())
    // The bottom bar gives its room to the keyboard while a line is typed; a rail stays.
    val isBottomBar = defaultType == NavigationSuiteType.NavigationBar ||
        defaultType == NavigationSuiteType.ShortNavigationBarCompact ||
        defaultType == NavigationSuiteType.ShortNavigationBarMedium
    val navigationType = if (WindowInsets.isImeVisible && isBottomBar) {
        NavigationSuiteType.None
    } else defaultType

    NavigationSuiteScaffold(
        navigationSuiteType = navigationType,
        navigationItems = {
            NavigationSuiteItem(
                selected = tab == EvalTab.Calculation,
                onClick = { tab = EvalTab.Calculation },
                icon = { Icon(Icons.Filled.Functions, contentDescription = null) },
                label = { Text(stringResource(R.string.tab_calculation)) },
            )
            NavigationSuiteItem(
                selected = tab == EvalTab.References,
                onClick = { tab = EvalTab.References },
                icon = {
                    Icon(
                        if (tab == EvalTab.References) Icons.AutoMirrored.Filled.MenuBook
                        else Icons.AutoMirrored.Outlined.MenuBook,
                        contentDescription = null,
                    )
                },
                label = { Text(stringResource(R.string.tab_references)) },
            )
        },
    ) {
        tabStates.SaveableStateProvider(tab) {
            when (tab) {
                EvalTab.Calculation -> CalculationScreen()
                EvalTab.References -> ReferenceScreen(onShowSheet = { id ->
                    store.requestSheet(id)
                    tab = EvalTab.Calculation
                })
            }
        }
    }

    storageProblem?.let { problem ->
        AlertDialog(
            onDismissRequest = store::dismissStorageProblem,
            confirmButton = {
                TextButton(onClick = store::dismissStorageProblem) { Text(stringResource(R.string.ok)) }
            },
            title = {
                Text(
                    stringResource(
                        when (problem) {
                            StorageProblem.Unavailable -> R.string.storage_unavailable_title
                            StorageProblem.WriteFailed -> R.string.write_failed_title
                        },
                    ),
                )
            },
            text = {
                Text(
                    stringResource(
                        when (problem) {
                            StorageProblem.Unavailable -> R.string.storage_unavailable_message
                            StorageProblem.WriteFailed -> R.string.write_failed_message
                        },
                    ),
                )
            },
        )
    }
}
