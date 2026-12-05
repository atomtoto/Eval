package com.atom.eval.help

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.selection.SelectionContainer
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Close
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.atom.eval.R

/** « Utiliser Eval », as a full-screen dialog (iOS HelpView), written for Android. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HelpDialog(onDismiss: () -> Unit) {
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = { Text(stringResource(R.string.help_title)) },
                    navigationIcon = {
                        IconButton(onClick = onDismiss) { Icon(Icons.Outlined.Close, contentDescription = stringResource(R.string.close)) }
                    },
                )
            },
        ) { padding ->
            LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
                for (section in helpSections()) {
                    item {
                        Text(
                            section.title,
                            style = MaterialTheme.typography.titleSmall,
                            color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 24.dp, bottom = 8.dp).semantics { heading() },
                        )
                    }
                    items(section.blocks) { block -> Block(block) }
                }
            }
        }
    }
}

@Composable
private fun Block(block: HelpBlock) {
    val modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)
    when (block) {
        is HelpBlock.Paragraph -> Text(block.text, modifier = modifier)
        is HelpBlock.Example -> Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            SelectionContainer { Text(block.source, fontFamily = FontFamily.Monospace) }
            Text(block.explanation, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        is HelpBlock.Entry -> ListItem(
            headlineContent = { Text(block.label) },
            supportingContent = { Text(block.value, fontFamily = FontFamily.Monospace) },
            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        )
    }
}

private sealed interface HelpBlock {
    data class Paragraph(val text: String) : HelpBlock
    data class Example(val source: String, val explanation: String) : HelpBlock
    data class Entry(val label: String, val value: String) : HelpBlock
}

private class HelpSection(val title: String, vararg val blocks: HelpBlock)

private fun p(text: String) = HelpBlock.Paragraph(text)
private fun example(source: String, explanation: String) = HelpBlock.Example(source, explanation)

/** The help of iOS, with the gestures and places of the Android app. */
@Composable
private fun helpSections(): List<HelpSection> = listOf(
    HelpSection(
        stringResource(R.string.help_formulas),
        p(stringResource(R.string.help_formulas_1)),
        example("d = 0,5 * a * t²\na = 7,2 m/s²\nt = 3 s\nd =", stringResource(R.string.help_formulas_2_explanation)),
        p(stringResource(R.string.help_formulas_3)),
    ),
    HelpSection(
        stringResource(R.string.help_sheets),
        p(stringResource(R.string.help_sheets_1)),
        p(stringResource(R.string.help_sheets_2)),
        p(stringResource(R.string.help_sheets_3)),
        p(stringResource(R.string.help_sheets_4)),
    ),
    HelpSection(
        stringResource(R.string.help_input),
        p(stringResource(R.string.help_input_1)),
        p(stringResource(R.string.help_input_2)),
        p(stringResource(R.string.help_input_3)),
        p(stringResource(R.string.help_input_4)),
        p(stringResource(R.string.help_input_5)),
    ),
    HelpSection(
        stringResource(R.string.help_result),
        example("m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v²\nE =\nm * v =", stringResource(R.string.help_result_1_explanation)),
        p(stringResource(R.string.help_result_2)),
        p(stringResource(R.string.help_result_3)),
    ),
    HelpSection(
        stringResource(R.string.help_units),
        example("v = 72 km/h\nt = 2 s\nv * t =", stringResource(R.string.help_units_1_explanation)),
        p(stringResource(R.string.help_units_2)),
        p(stringResource(R.string.help_units_3)),
        p(stringResource(R.string.help_units_4)),
        p(stringResource(R.string.help_units_5)),
        p(stringResource(R.string.help_units_6)),
    ),
    HelpSection(
        stringResource(R.string.help_display),
        example("v = 20 m/s → km/h", stringResource(R.string.help_display_1_explanation)),
        example("m_e*c^2 -> MeV", stringResource(R.string.help_display_2_explanation)),
        p(stringResource(R.string.help_display_3)),
        p(stringResource(R.string.help_display_4)),
    ),
    HelpSection(
        stringResource(R.string.help_functions),
        HelpBlock.Entry(stringResource(R.string.help_functions_1_label), "+  −  *  /  ^"),
        HelpBlock.Entry(stringResource(R.string.help_functions_2_label), "×  ÷  ²  ³  √  ( )"),
        HelpBlock.Entry(stringResource(R.string.help_functions_3_label), "sqrt, cbrt, root, exp, ln, log"),
        HelpBlock.Entry(stringResource(R.string.help_functions_4_label), "sin, cos, tan, asin, acos, atan, atan2"),
        HelpBlock.Entry(stringResource(R.string.help_functions_5_label), "sinh, cosh, tanh, abs, min, max, floor, ceil, round"),
        example("sqrt(9 m²) =\nsin(30 deg) =\n2 * pi =", stringResource(R.string.help_functions_6_explanation)),
        example("max(2,5; 3) =", stringResource(R.string.help_functions_7_explanation)),
        example("asin(0,5) → °", stringResource(R.string.help_functions_8_explanation)),
        p(stringResource(R.string.help_functions_9)),
    ),
    HelpSection(
        stringResource(R.string.help_percent),
        example("P = 200 W\nP * 15 % =", stringResource(R.string.help_percent_1_explanation)),
        example("n = 6\nn! =", stringResource(R.string.help_percent_2_explanation)),
    ),
    HelpSection(
        stringResource(R.string.help_equation),
        example("3x^2 + 2x - 3 = 0\nx =", stringResource(R.string.help_equation_1_explanation)),
        p(stringResource(R.string.help_equation_2)),
        example("E = 1000 J\nm = 80 kg\nv = ? m/s\nE == 0,5 * m * v²", stringResource(R.string.help_equation_3_explanation)),
    ),
    HelpSection(
        stringResource(R.string.help_simplify),
        example("E = 0,5 * m * v^2 * 2 / m", stringResource(R.string.help_simplify_1_explanation)),
        p(stringResource(R.string.help_simplify_2)),
    ),
    HelpSection(
        stringResource(R.string.help_scan),
        p(stringResource(R.string.help_scan_1)),
        p(stringResource(R.string.help_scan_2)),
    ),
    HelpSection(
        stringResource(R.string.help_ruler),
        p(stringResource(R.string.help_ruler_1)),
        p(stringResource(R.string.help_ruler_2)),
        p(stringResource(R.string.help_ruler_3)),
        p(stringResource(R.string.help_ruler_4)),
    ),
    HelpSection(
        stringResource(R.string.help_plot),
        p(stringResource(R.string.help_plot_1)),
    ),
    HelpSection(
        stringResource(R.string.help_constants),
        example("h * c / lambda =\nlambda = 550 nm", stringResource(R.string.help_constants_1_explanation)),
        p(stringResource(R.string.help_constants_2)),
        p(stringResource(R.string.help_constants_3)),
        p(stringResource(R.string.help_constants_4)),
        p(stringResource(R.string.help_constants_5)),
    ),
    HelpSection(
        stringResource(R.string.help_dimension),
        example("2 m + 3 s", stringResource(R.string.help_dimension_1_explanation)),
        example("F == m * a\nF = 14,4 N\nm = 2 kg\na = 7,2 m/s²", stringResource(R.string.help_dimension_2_explanation)),
        p(stringResource(R.string.help_dimension_3)),
    ),
    HelpSection(
        stringResource(R.string.help_edit),
        p(stringResource(R.string.help_edit_1)),
        p(stringResource(R.string.help_edit_2)),
        p(stringResource(R.string.help_edit_3)),
        p(stringResource(R.string.help_edit_4)),
    ),
    HelpSection(
        stringResource(R.string.help_accessibility),
        p(stringResource(R.string.help_accessibility_1)),
        p(stringResource(R.string.help_accessibility_2)),
    ),
)
