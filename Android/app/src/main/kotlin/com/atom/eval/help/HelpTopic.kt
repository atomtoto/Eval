package com.atom.eval.help

import android.content.res.Resources
import androidx.annotation.StringRes
import com.atom.eval.R
import eval.bridge.NumberText
import java.text.BreakIterator
import java.text.Normalizer

/** One paragraph of a help page. */
sealed interface HelpItem {
    data class Paragraph(@param:StringRes val text: Int) : HelpItem
    /** Lines to type, then what they show. */
    data class Example(val source: String, @param:StringRes val explanation: Int) : HelpItem
    /** A kind of notation, then its signs. */
    data class Notation(@param:StringRes val kind: Int, val signs: String) : HelpItem
}

private fun text(@StringRes text: Int) = HelpItem.Paragraph(text)
private fun example(source: String, @StringRes explanation: Int) = HelpItem.Example(source, explanation)
private fun notation(@StringRes kind: Int, signs: String) = HelpItem.Notation(kind, signs)

/** The pages of the help: those of iOS (HelpTopics.swift), with the gestures and places of the Android app. */
enum class HelpTopic(@param:StringRes val title: Int, vararg val items: HelpItem) {
    FirstSteps(
        R.string.help_steps,
        text(R.string.help_steps_1),
        example("m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v² =", R.string.help_steps_2),
        text(R.string.help_steps_3),
        text(R.string.help_steps_4),
        text(R.string.help_steps_5),
        text(R.string.help_steps_6),
    ),
    Input(
        R.string.help_input,
        text(R.string.help_input_1),
        text(R.string.help_input_2),
        text(R.string.help_input_3),
        text(R.string.help_input_4),
        text(R.string.help_input_5),
    ),
    MathInput(
        R.string.help_math,
        text(R.string.help_math_1),
        text(R.string.help_math_2),
        text(R.string.help_math_3),
    ),
    Result(
        R.string.help_result,
        example("m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v²\nE =\nm * v =", R.string.help_result_1),
        text(R.string.help_result_2),
        text(R.string.help_result_3),
    ),
    Units(
        R.string.help_units,
        example("v = 72 km/h\nt = 2 s\nv * t =", R.string.help_units_1),
        text(R.string.help_units_2),
        text(R.string.help_units_3),
        text(R.string.help_units_4),
        text(R.string.help_units_5),
        text(R.string.help_units_6),
    ),
    Durations(
        R.string.help_durations,
        example("d = 1 h 30 min\nd → min", R.string.help_durations_1),
        example("T = 20 °C\nT → °F", R.string.help_durations_2),
        text(R.string.help_durations_3),
    ),
    Display(
        R.string.help_display,
        example("v = 20 m/s → km/h", R.string.help_display_1),
        example("m_e*c^2 -> MeV", R.string.help_display_2),
        text(R.string.help_display_3),
        text(R.string.help_display_4),
    ),
    Advice(
        R.string.help_advice,
        text(R.string.help_advice_1),
        example("m = 80 kg\nv = 5 m/s\nE = 0,5 m v² =", R.string.help_advice_2),
        example("m = 2 kg\nh = 3 m\nE = mgh =", R.string.help_advice_3),
        example("theta = 30\nsin(theta) =", R.string.help_advice_4),
        text(R.string.help_advice_5),
    ),
    Functions(
        R.string.help_functions,
        notation(R.string.help_functions_arithmetic, "+  −  *  /  ^"),
        notation(R.string.help_functions_notation, "×  ÷  ²  ³  √  ( )  | |"),
        notation(R.string.help_functions_roots, "sqrt, cbrt, root, exp, ln, log"),
        notation(R.string.help_functions_trigonometry, "sin, cos, tan, asin, acos, atan, atan2"),
        notation(R.string.help_functions_other, "sinh, cosh, tanh, abs, min, max, floor, ceil, round"),
        example("sqrt(9 m²) =\nsin(30 deg) =\n2 * pi =", R.string.help_functions_1),
        text(R.string.help_functions_2),
        example("max(2,5; 3) =", R.string.help_functions_3),
        example("asin(0,5) → °", R.string.help_functions_4),
        text(R.string.help_functions_5),
        example("P = 200 W\nP * 15 % =", R.string.help_functions_6),
        example("n = 6\nn! =", R.string.help_functions_7),
    ),
    OwnFunctions(
        R.string.help_own,
        example("f(x) = x² + 1\nf(3) =", R.string.help_own_1),
        example("A(a; b) = a * b\nA(2 m; 3 m) =", R.string.help_own_2),
        text(R.string.help_own_3),
    ),
    Equation(
        R.string.help_equation,
        example("3x^2 + 2x - 3 = 0\nx =", R.string.help_equation_1),
        text(R.string.help_equation_2),
        text(R.string.help_equation_3),
        example("E = 1000 J\nm = 80 kg\nv = ? m/s\nE == 0,5 * m * v²", R.string.help_equation_4),
    ),
    Dimension(
        R.string.help_dimension,
        example("2 m + 3 s", R.string.help_dimension_1),
        example("F == m * a\nF = 14,4 N\nm = 2 kg\na = 7,2 m/s²", R.string.help_dimension_2),
        text(R.string.help_dimension_3),
    ),
    Ruler(
        R.string.help_ruler,
        text(R.string.help_ruler_1),
        text(R.string.help_ruler_2),
        text(R.string.help_ruler_3),
        text(R.string.help_ruler_4),
    ),
    Plot(
        R.string.help_plot,
        text(R.string.help_plot_1),
        text(R.string.help_plot_2),
        text(R.string.help_plot_3),
    ),
    Simplify(
        R.string.help_simplify,
        example("E = 0,5 * m * v^2 * 2 / m", R.string.help_simplify_1),
        text(R.string.help_simplify_2),
    ),
    Scan(
        R.string.help_scan,
        text(R.string.help_scan_1),
        text(R.string.help_scan_2),
        text(R.string.help_scan_3),
    ),
    Constants(
        R.string.help_constants,
        example("h * c / lambda =\nlambda = 550 nm", R.string.help_constants_1),
        text(R.string.help_constants_2),
        text(R.string.help_constants_3),
        text(R.string.help_constants_4),
        text(R.string.help_constants_5),
        text(R.string.help_constants_6),
    ),
    Organize(
        R.string.help_organize,
        text(R.string.help_organize_1),
        text(R.string.help_organize_2),
        text(R.string.help_organize_3),
    ),
    Keep(
        R.string.help_keep,
        text(R.string.help_keep_1),
        text(R.string.help_keep_2),
        text(R.string.help_keep_3),
    ),
    Edit(
        R.string.help_edit,
        text(R.string.help_edit_1),
        text(R.string.help_edit_2),
        text(R.string.help_edit_3),
        text(R.string.help_edit_4),
    ),
    Settings(R.string.settings, text(R.string.help_settings_1)),
    Accessibility(
        R.string.help_accessibility,
        text(R.string.help_accessibility_1),
        text(R.string.help_accessibility_2),
    ),
}

/** The sections of the index. */
enum class HelpSection(@param:StringRes val title: Int, vararg val topics: HelpTopic) {
    Start(R.string.help_section_start, HelpTopic.FirstSteps, HelpTopic.Input, HelpTopic.MathInput, HelpTopic.Result),
    Calculate(
        R.string.help_section_calculate,
        HelpTopic.Units, HelpTopic.Durations, HelpTopic.Display, HelpTopic.Advice, HelpTopic.Functions,
        HelpTopic.OwnFunctions, HelpTopic.Equation, HelpTopic.Dimension,
    ),
    Explore(
        R.string.help_section_explore,
        HelpTopic.Ruler, HelpTopic.Plot, HelpTopic.Simplify, HelpTopic.Scan, HelpTopic.Constants,
    ),
    Sheets(
        R.string.help_section_sheets,
        HelpTopic.Organize, HelpTopic.Keep, HelpTopic.Edit, HelpTopic.Settings, HelpTopic.Accessibility,
    ),
}

/** A topic found by a search, with the sentence that matches; null when its title does. */
class HelpResult(val topic: HelpTopic, val passage: String?)

/** The topics whose title or text holds what is searched for, titles first. */
fun searchHelp(query: String, resources: Resources): List<HelpResult> {
    val words = query.trim().folded()
    return HelpTopic.entries.mapNotNull { topic ->
        if (words in resources.getString(topic.title).folded()) return@mapNotNull HelpResult(topic, passage = null)
        topic.items.map { it.searchedText(resources) }.firstOrNull { words in it.folded() }
            ?.let { HelpResult(topic, it.sentence(words)) }
    }.sortedBy { it.passage != null }
}

private fun HelpItem.searchedText(resources: Resources): String = when (this) {
    is HelpItem.Paragraph -> resources.getString(text)
    is HelpItem.Example -> "${NumberText.example(source).replace("\n", " ; ")}. ${resources.getString(explanation)}"
    is HelpItem.Notation -> "${resources.getString(kind)} : $signs"
}

/** The first sentence that holds [words], or the whole text when they run over two of them. */
private fun String.sentence(words: String): String {
    val sentences = BreakIterator.getSentenceInstance().also { it.setText(this) }
    var start = sentences.first()
    var end = sentences.next()
    while (end != BreakIterator.DONE) {
        val sentence = substring(start, end)
        if (words in sentence.folded()) return sentence.trim()
        start = end
        end = sentences.next()
    }
    return this
}

private val accents = Regex("\\p{Mn}+")

/** Without case, accents, typographic apostrophes or non-breaking spaces, to compare with what is typed. */
private fun String.folded(): String =
    Normalizer.normalize(this, Normalizer.Form.NFD).replace(accents, "").lowercase()
        .replace('’', '\'').replace('\u00A0', ' ').replace('\u202F', ' ')
