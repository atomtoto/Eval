package com.atom.eval.sheet

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Close
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.ShowChart
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.atom.eval.R
import com.atom.eval.ui.EmptyState
import eval.bridge.NumberText
import eval.bridge.PlotData
import eval.bridge.PlotInput
import eval.bridge.SheetEditor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow

/** A plot asked from the menu of a line: against a ruler variable, or a name the sheet does not declare. */
data class PlotRequest(val resultLineId: String, val variableLineId: String? = null, val undeclaredName: String? = null) {
    companion object {
        /** Keeps the open plot, if any, when the screen turns. */
        val Saver: Saver<PlotRequest?, Any> = listSaver(
            save = { listOf(it?.resultLineId, it?.variableLineId, it?.undeclaredName) },
            restore = { (result, variable, name) -> result?.let { PlotRequest(it, variable, name) } },
        )
    }
}

/**
 * « Tracer en fonction de » (iOS PlotView): the result of a line over an interval of a
 * variable, a dashed line at its current value, and a touch that reads a value.
 * Points where the calculation fails leave a gap in the curve.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlotDialog(request: PlotRequest, viewModel: SheetViewModel, onDismiss: () -> Unit) {
    val start = remember(request) { viewModel.plotInterval(request) }
    var lower by rememberSaveable { mutableStateOf(NumberText.editable(start?.lowerBound ?: -10.0)) }
    var upper by rememberSaveable { mutableStateOf(NumberText.editable(start?.upperBound ?: 10.0)) }
    // The interval of the curve shown; the fields may hold another one, not drawn yet.
    var interval by rememberSaveable { mutableStateOf((start?.lowerBound ?: -10.0) to (start?.upperBound ?: 10.0)) }
    var isInvalid by rememberSaveable { mutableStateOf(false) }
    val input = remember(request, interval) { viewModel.plotInput(request, interval.first, interval.second) }
    var data by remember(input) { mutableStateOf<PlotData?>(null) }
    LaunchedEffect(input) { data = input?.let { withContext(Dispatchers.Default) { SheetEditor.samplePlot(it) } } }
    val focusManager = LocalFocusManager.current

    fun draw() {
        val from = NumberText.parse(lower)
        val to = NumberText.parse(upper)
        isInvalid = from == null || to == null || from >= to
        if (from == null || to == null || from >= to) return
        focusManager.clearFocus()
        interval = from to to
        // Kept with the variable, as the interval of its ruler.
        viewModel.setPlotInterval(request, from, to)
    }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = {
                        Text(
                            input?.let { stringResource(R.string.plot_title, it.resultName, it.variableName) }.orEmpty(),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    },
                    navigationIcon = {
                        IconButton(onClick = onDismiss) { Icon(Icons.Outlined.Close, contentDescription = stringResource(R.string.close)) }
                    },
                )
            },
        ) { padding ->
            Column(
                Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).imePadding().padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                input?.currentResult?.let { Text(it, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary) }
                val unit = input?.variableUnit.orEmpty()
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    BoundField(R.string.plot_minimum, unit, lower, isInvalid, ImeAction.Next, Modifier.weight(1f)) { lower = it }
                    BoundField(R.string.plot_maximum, unit, upper, isInvalid, ImeAction.Done, Modifier.weight(1f), onDone = ::draw) { upper = it }
                    Button(onClick = ::draw) { Text(stringResource(R.string.plot_draw)) }
                }
                if (isInvalid) {
                    Text(
                        stringResource(R.string.plot_interval_invalid),
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                    )
                }
                val plot = data
                when {
                    input == null || plot?.failure == "missingLine" -> PlotFailure(R.string.plot_failed, R.string.plot_missing_line)
                    plot == null -> Text(stringResource(R.string.plot_computing), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    plot.failure == "emptyInterval" -> PlotFailure(R.string.plot_failed, R.string.plot_interval_invalid)
                    plot.failure != null -> PlotFailure(R.string.plot_undefined, R.string.plot_undefined_message)
                    else -> Chart(input, plot, Modifier.fillMaxWidth().weight(1f))
                }
            }
        }
    }
}

/** A bound of the interval, in the unit of the variable. */
@Composable
private fun BoundField(
    label: Int,
    unit: String,
    value: String,
    isError: Boolean,
    imeAction: ImeAction,
    modifier: Modifier = Modifier,
    onDone: (() -> Unit)? = null,
    onChange: (String) -> Unit,
) {
    OutlinedTextField(
        value = value,
        onValueChange = onChange,
        modifier = modifier,
        label = { Text(stringResource(label), maxLines = 1, overflow = TextOverflow.Ellipsis) },
        suffix = if (unit.isEmpty()) null else { { Text(unit) } },
        isError = isError,
        singleLine = true,
        // Not a decimal keyboard, where the minus sign may be missing.
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Ascii, autoCorrectEnabled = false, imeAction = imeAction),
        keyboardActions = KeyboardActions(onDone = onDone?.let { { it() } }),
    )
}

/** Why there is no curve. */
@Composable
private fun PlotFailure(title: Int, message: Int) {
    EmptyState(icon = Icons.Outlined.ShowChart, title = stringResource(title), message = stringResource(message))
}

/** The curve in its frame: graduated axes with their units, the current value, the value read. */
@Composable
private fun Chart(input: PlotInput, data: PlotData, modifier: Modifier) {
    val colors = MaterialTheme.colorScheme
    val measurer = rememberTextMeasurer()
    val labelStyle = MaterialTheme.typography.labelSmall.copy(color = colors.onSurfaceVariant)
    val segments = remember(data) { data.segments.map { it.xs.zip(it.ys) } }
    val points = remember(segments) { segments.flatten() }
    val yRange = remember(points) { niceRange(points.minOfOrNull { it.second } ?: 0.0, points.maxOfOrNull { it.second } ?: 1.0) }
    val xRange = data.lowerBound to data.upperBound
    var selectedX by remember(data) { mutableStateOf<Double?>(null) }
    val xTitle = axisTitle(input.variableName, input.variableUnit)
    val yTitle = axisTitle(input.resultName, data.resultUnit)
    val selected = selectedX?.let { x -> points.minByOrNull { abs(it.first - x) } }
    val description = stringResource(R.string.plot_title, input.resultName, input.variableName)
    val yTicks = remember(yRange) { ticks(yRange.first, yRange.second).map { it to number(it, "") } }
    val xTicks = remember(xRange) { ticks(xRange.first, xRange.second).map { it to number(it, "") } }
    val density = LocalDensity.current
    // Room for the widest value of the vertical axis.
    val margin = remember(yTicks, labelStyle, density) {
        with(density) { (yTicks.maxOfOrNull { measurer.measure(it.second, labelStyle).size.width } ?: 0) + 12.dp.toPx() }
    }

    Column(modifier) {
        Text(
            selected?.let { "${input.variableName} = ${number(it.first, input.variableUnit)}   ${input.resultName} = ${number(it.second, data.resultUnit)}" }
                ?: stringResource(R.string.plot_touch_hint),
            style = MaterialTheme.typography.bodyMedium,
            color = if (selected != null) colors.onSurface else colors.onSurfaceVariant,
            modifier = Modifier.heightIn(min = 24.dp),
        )
        Canvas(
            Modifier
                .fillMaxWidth()
                .weight(1f)
                .semantics { contentDescription = description }
                .pointerInput(data, margin) {
                    fun read(x: Float) {
                        val right = size.width - 8.dp.toPx()
                        selectedX = xRange.first + ((x - margin) / (right - margin)).coerceIn(0f, 1f) * (xRange.second - xRange.first)
                    }
                    coroutineScope {
                        launch { detectTapGestures { read(it.x) } }
                        launch { detectDragGestures { change, _ -> read(change.position.x) } }
                    }
                },
        ) {
            val left = margin
            val right = size.width - 8.dp.toPx()
            val top = 20.dp.toPx()
            val bottom = size.height - 40.dp.toPx()
            fun px(x: Double) = (left + (x - xRange.first) / (xRange.second - xRange.first) * (right - left)).toFloat()
            fun py(y: Double) = (bottom - (y - yRange.first) / (yRange.second - yRange.first) * (bottom - top)).toFloat()

            // Graduations and their values.
            for ((y, text) in yTicks) {
                drawLine(colors.outlineVariant, Offset(left, py(y)), Offset(right, py(y)), 1.dp.toPx())
                val size = measurer.measure(text, labelStyle).size
                label(measurer, text, Offset(left - size.width - 6.dp.toPx(), py(y) - size.height / 2f), labelStyle)
            }
            // A value that would cover the one before it is left out.
            var lastEnd = Float.NEGATIVE_INFINITY
            for ((x, text) in xTicks) {
                drawLine(colors.outlineVariant, Offset(px(x), top), Offset(px(x), bottom), 1.dp.toPx())
                val width = measurer.measure(text, labelStyle).size.width
                val start = (px(x) - width / 2f).coerceAtMost(this.size.width - width)
                if (start < lastEnd) continue
                label(measurer, text, Offset(start, bottom + 4.dp.toPx()), labelStyle)
                lastEnd = start + width + 8.dp.toPx()
            }
            label(measurer, yTitle, Offset(4.dp.toPx(), 0f), labelStyle)
            label(measurer, xTitle, Offset(right - measurer.measure(xTitle, labelStyle).size.width, bottom + 20.dp.toPx()), labelStyle)

            // The current value, dashed.
            input.currentValue?.takeIf { it in xRange.first..xRange.second }?.let { current ->
                drawLine(colors.onSurfaceVariant, Offset(px(current), top), Offset(px(current), bottom), 1.5.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx())))
            }
            // The curve, one stroke per segment: failures leave gaps.
            for (segment in segments) {
                if (segment.size == 1) {
                    drawCircle(colors.primary, 2.5.dp.toPx(), Offset(px(segment[0].first), py(segment[0].second)))
                    continue
                }
                val path = Path()
                segment.forEachIndexed { index, (x, y) ->
                    if (index == 0) path.moveTo(px(x), py(y)) else path.lineTo(px(x), py(y))
                }
                drawPath(path, colors.primary, style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
            selected?.let { (x, y) ->
                drawLine(colors.primary.copy(alpha = 0.5f), Offset(px(x), top), Offset(px(x), bottom), 1.dp.toPx())
                drawCircle(colors.primary, 5.dp.toPx(), Offset(px(x), py(y)))
            }
        }
    }
}

private fun androidx.compose.ui.graphics.drawscope.DrawScope.label(measurer: TextMeasurer, text: String, at: Offset, style: TextStyle) {
    drawText(measurer, text, at, style)
}

private fun axisTitle(name: String, unit: String) = if (unit.isEmpty()) name else "$name ($unit)"

/** A value as the sheet writes it, with its unit. */
private fun number(value: Double, unit: String) = NumberText.format(value, unit, false)

/** A range rounded out to graduations, never empty. */
private fun niceRange(minimum: Double, maximum: Double): Pair<Double, Double> {
    if (minimum == maximum) return (minimum - 1) to (maximum + 1)
    val step = tickStep(minimum, maximum)
    return floor(minimum / step) * step to ceil(maximum / step) * step
}

/** About five graduations, at 1, 2 or 5 times a power of ten. */
private fun tickStep(minimum: Double, maximum: Double): Double {
    val rough = (maximum - minimum) / 5
    val power = 10.0.pow(floor(log10(rough)))
    return listOf(1.0, 2.0, 5.0, 10.0).map { it * power }.first { it >= rough }
}

private fun ticks(minimum: Double, maximum: Double): List<Double> {
    val step = tickStep(minimum, maximum)
    val first = ceil(minimum / step) * step
    return generateSequence(first) { it + step }.takeWhile { it <= maximum + step * 1e-9 }.map { if (abs(it) < step * 1e-9) 0.0 else it }.toList()
}
