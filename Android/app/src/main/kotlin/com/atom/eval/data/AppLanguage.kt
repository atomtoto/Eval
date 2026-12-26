package com.atom.eval.data

import android.content.Context
import com.atom.eval.R
import eval.bridge.EvalSettings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * The language of the app: that of the texts Android shows, among those of `res`. The
 * engine follows it for its messages, the examples, the spoken formulas and the decimal
 * separator, so that a sheet never mixes two languages.
 */
object AppLanguage {
    private val _tag = MutableStateFlow("")

    /** Such as `fr-FR`: the language with the region of the device, which chooses the decimal separator. */
    val tag: StateFlow<String> = _tag.asStateFlow()

    /** Follows the texts of [context]; true when their language changed. */
    fun follow(context: Context): Boolean {
        val language = context.getString(R.string.language_code)
        val locales = context.resources.configuration.locales
        val region = (0 until locales.size()).map(locales::get).firstOrNull { it.language == language }?.country.orEmpty()
        val tag = if (region.isEmpty()) language else "$language-$region"
        if (tag == _tag.value) return false
        EvalSettings.setLanguage(tag)
        _tag.value = tag
        return true
    }
}
