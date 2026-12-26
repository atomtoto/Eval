package com.atom.eval.settings

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Close
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.drawable.toBitmap
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.atom.eval.R
import com.atom.eval.about.AboutMeScreen
import com.atom.eval.about.aboutMeContent
import com.atom.eval.appSettings
import com.atom.eval.data.Accent
import com.atom.eval.data.AppIcon
import com.atom.eval.data.AppIconChoice
import com.atom.eval.data.AppSettings
import com.atom.eval.data.FormulaInputMode
import com.atom.eval.feedback.FeedbackScreen
import com.atom.eval.ui.BackButton
import com.atom.eval.ui.FullScreenDialog
import kotlin.math.roundToInt

private enum class SettingsScreen { Root, About, Feedback }

/** « Réglages », as a full-screen dialog (iOS SettingsView), with About Me and feedback pushed inside. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsDialog(onDismiss: () -> Unit) {
    var screen by rememberSaveable { mutableStateOf(SettingsScreen.Root) }
    var feedbackBack by rememberSaveable { mutableStateOf(SettingsScreen.Root) }
    // Kept while another screen shows.
    val listState = rememberLazyListState()
    val back = {
        screen = if (screen == SettingsScreen.Feedback) feedbackBack else SettingsScreen.Root
    }

    FullScreenDialog(onDismissRequest = { if (screen == SettingsScreen.Root) onDismiss() else back() }) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = {
                        Text(
                            when (screen) {
                                SettingsScreen.Root -> stringResource(R.string.settings)
                                SettingsScreen.About -> aboutMeContent(stringResource(R.string.language_code)).title
                                SettingsScreen.Feedback -> stringResource(R.string.feedback)
                            },
                        )
                    },
                    navigationIcon = {
                        if (screen == SettingsScreen.Root) {
                            IconButton(onClick = onDismiss) {
                                Icon(Icons.Outlined.Close, contentDescription = stringResource(R.string.close))
                            }
                        } else {
                            BackButton(onClick = back)
                        }
                    },
                )
            },
        ) { padding ->
            when (screen) {
                SettingsScreen.Root -> SettingsContent(
                    listState = listState,
                    contentPadding = padding,
                    onFeedback = {
                        feedbackBack = SettingsScreen.Root
                        screen = SettingsScreen.Feedback
                    },
                    onAbout = { screen = SettingsScreen.About },
                )
                SettingsScreen.About -> AboutMeScreen(
                    contentPadding = padding,
                    onFeedback = {
                        feedbackBack = SettingsScreen.About
                        screen = SettingsScreen.Feedback
                    },
                )
                SettingsScreen.Feedback -> FeedbackScreen(contentPadding = padding)
            }
        }
    }
}

@Composable
private fun SettingsContent(
    listState: LazyListState,
    contentPadding: PaddingValues,
    onFeedback: () -> Unit,
    onAbout: () -> Unit,
) {
    val settings = LocalContext.current.appSettings
    val inputMode by settings.inputMode.collectAsStateWithLifecycle()
    val digits by settings.significantDigits.collectAsStateWithLifecycle()
    val lineNumbers by settings.lineNumbers.collectAsStateWithLifecycle()
    val accent by settings.accent.collectAsStateWithLifecycle()
    val warmBackground by settings.warmBackground.collectAsStateWithLifecycle()
    val iconChoice by settings.iconChoice.collectAsStateWithLifecycle()

    LazyColumn(Modifier.fillMaxSize(), state = listState, contentPadding = contentPadding) {
        item { Header(R.string.formula_input) }
        item { Choice(R.string.input_text, inputMode == FormulaInputMode.Text) { settings.setInputMode(FormulaInputMode.Text) } }
        item { Choice(R.string.input_math, inputMode == FormulaInputMode.Math) { settings.setInputMode(FormulaInputMode.Math) } }
        item { Footer(R.string.formula_input_footer) }

        item {
            val title = stringResource(R.string.significant_digits)
            ListItem(
                headlineContent = {
                    Row {
                        Text(title, Modifier.weight(1f))
                        Text(digits.toString(), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                },
                supportingContent = {
                    // 3 to 12 digits, one step at a time.
                    Slider(
                        value = digits.toFloat(),
                        onValueChange = { settings.setSignificantDigits(it.roundToInt()) },
                        modifier = Modifier.semantics {
                            contentDescription = title
                            stateDescription = digits.toString()
                        },
                        valueRange = AppSettings.MINIMUM_DIGITS.toFloat()..AppSettings.MAXIMUM_DIGITS.toFloat(),
                        steps = AppSettings.MAXIMUM_DIGITS - AppSettings.MINIMUM_DIGITS - 1,
                    )
                },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
            )
        }
        item { Footer(R.string.significant_digits_footer) }

        item { Toggle(R.string.line_numbers, lineNumbers, settings::setLineNumbers) }
        item { Footer(R.string.line_numbers_footer) }

        item { Header(R.string.accent_color) }
        item { Choice(R.string.accent_orange, accent == Accent.Orange, swatch = Color(0xFFDD5500)) { settings.setAccent(Accent.Orange) } }
        item { Choice(R.string.accent_blue, accent == Accent.Blue, swatch = Color(0xFF0B57D0)) { settings.setAccent(Accent.Blue) } }

        item { Toggle(R.string.warm_background, warmBackground, settings::setWarmBackground) }
        item { Footer(R.string.warm_background_footer) }

        // The launcher icon follows the accent, as on iOS.
        item { Header(R.string.app_icon) }
        item {
            IconChoice(
                text = R.string.icon_lens,
                selected = iconChoice == AppIconChoice.Lens,
                preview = AppIcon.preview(AppIconChoice.Lens, accent),
                onSelect = { settings.setIconChoice(AppIconChoice.Lens) },
            )
        }
        item {
            IconChoice(
                text = R.string.icon_point,
                selected = iconChoice == AppIconChoice.Point,
                preview = AppIcon.preview(AppIconChoice.Point, accent),
                onSelect = { settings.setIconChoice(AppIconChoice.Point) },
            )
        }
        item { Footer(R.string.icon_footer) }

        item { Header(R.string.feedback) }
        item { NavigationRow(stringResource(R.string.send_feedback), onFeedback) }
        item { Footer(R.string.send_feedback_footer) }

        item { Header(R.string.about) }
        item { NavigationRow(aboutMeContent(stringResource(R.string.language_code)).title, onAbout) }
    }
}

/** A row that pushes another screen inside « Réglages », as a NavigationLink on iOS. */
@Composable
private fun NavigationRow(text: String, onClick: () -> Unit) {
    ListItem(
        headlineContent = { Text(text) },
        trailingContent = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.clickable(onClick = onClick),
    )
}

/** A « Icône de l'app » choice, with the launcher icon it gives the app as its preview. */
@Composable
private fun IconChoice(text: Int, selected: Boolean, preview: Int, onSelect: () -> Unit) {
    val resources = LocalResources.current
    val iconSize = 36.dp
    val pixels = with(LocalDensity.current) { iconSize.roundToPx() }
    val icon = remember(resources, preview, pixels) {
        checkNotNull(ResourcesCompat.getDrawable(resources, preview, null)).toBitmap(pixels, pixels).asImageBitmap()
    }
    ListItem(
        headlineContent = { Text(stringResource(text)) },
        leadingContent = { RadioButton(selected = selected, onClick = null) },
        trailingContent = {
            Image(
                bitmap = icon,
                contentDescription = null,
                modifier = Modifier.size(iconSize),
            )
        },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.selectable(selected = selected, onClick = onSelect, role = Role.RadioButton),
    )
}

@Composable
private fun Header(text: Int) {
    Text(
        stringResource(text),
        style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 24.dp, bottom = 4.dp),
    )
}

@Composable
private fun Footer(text: Int) {
    Text(
        stringResource(text),
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp),
    )
}

@Composable
private fun Choice(text: Int, selected: Boolean, swatch: Color? = null, onSelect: () -> Unit) {
    ListItem(
        headlineContent = { Text(stringResource(text)) },
        leadingContent = { RadioButton(selected = selected, onClick = null) },
        trailingContent = swatch?.let { { Box(Modifier.size(20.dp).background(it, CircleShape)) } },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.selectable(selected = selected, onClick = onSelect, role = Role.RadioButton),
    )
}

@Composable
private fun Toggle(text: Int, checked: Boolean, onChange: (Boolean) -> Unit) {
    ListItem(
        headlineContent = { Text(stringResource(text)) },
        trailingContent = { Switch(checked = checked, onCheckedChange = null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.toggleable(value = checked, onValueChange = onChange, role = Role.Switch),
    )
}
