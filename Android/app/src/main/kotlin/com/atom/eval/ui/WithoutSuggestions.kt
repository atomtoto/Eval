package com.atom.eval.ui

import android.text.InputType
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.InterceptPlatformTextInput
import androidx.compose.ui.platform.PlatformTextInputInterceptor

/**
 * Text fields whose keyboard neither corrects nor guesses words, for formulas: a keyboard
 * that is only asked not to correct still turns « Ec » into « Bc ».
 */
@Composable
fun WithoutSuggestions(content: @Composable () -> Unit) = InterceptPlatformTextInput(noSuggestions, content)

private val noSuggestions = PlatformTextInputInterceptor { request, nextHandler ->
    nextHandler.startInputMethod { attributes ->
        request.createInputConnection(attributes).also {
            attributes.inputType = attributes.inputType or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        }
    }
}
