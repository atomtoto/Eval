package com.atom.eval.ui

import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalWindowInfo
import kotlinx.coroutines.delay

/**
 * Gives the caret and the keyboard to a field while [isWanted]: when it appears, and when its window
 * comes back to the front, as after a turn of the phone. The system drops a request made while the
 * window settles, so it is repeated until the keyboard is there.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TakeKeyboard(field: FocusRequester, isWanted: Boolean) {
    val keyboard = LocalSoftwareKeyboardController.current
    val isInFront = LocalWindowInfo.current.isWindowFocused
    val isShown by rememberUpdatedState(WindowInsets.isImeVisible)
    LaunchedEffect(field, isWanted, isInFront) {
        if (!isWanted || !isInFront) return@LaunchedEffect
        field.requestFocus()
        // Never there with a physical keyboard: the requests end.
        repeat(4) {
            keyboard?.show()
            delay(500)
            if (isShown) return@LaunchedEffect
        }
    }
}
