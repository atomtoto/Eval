package com.atom.eval.ui

import android.view.Window
import android.view.WindowManager.LayoutParams.SOFT_INPUT_MASK_ADJUST
import android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE
import android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_UNSPECIFIED
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.window.DialogWindowProvider
import kotlinx.coroutines.delay

/**
 * Gives the caret and the keyboard to a field while [isWanted]: when it appears, and when its window
 * comes back to the front, as after a turn of the phone.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TakeKeyboard(field: FocusRequester, isWanted: Boolean) {
    val window = (LocalView.current.parent as? DialogWindowProvider)?.window ?: LocalActivity.current?.window
    val keyboard = LocalSoftwareKeyboardController.current
    val isInFront = LocalWindowInfo.current.isWindowFocused
    val isShown by rememberUpdatedState(WindowInsets.isImeVisible)
    LaunchedEffect(field, isWanted, isInFront) {
        // Without this the system hides the keyboard when the window comes to the front, maybe after the request.
        window?.setKeyboardState(if (isWanted) SOFT_INPUT_STATE_ALWAYS_VISIBLE else SOFT_INPUT_STATE_UNSPECIFIED)
        if (!isWanted || !isInFront) return@LaunchedEffect
        field.requestFocus()
        keyboard?.show()
        // A window that settles may drop the request: it is repeated until the keyboard is there, and stays.
        // The requests end, since a physical keyboard shows none.
        var timesSeen = 0
        repeat(5) {
            delay(400)
            timesSeen = if (isShown) timesSeen + 1 else 0
            if (timesSeen == 2) return@LaunchedEffect
            if (!isShown) keyboard?.show()
        }
    }
    DisposableEffect(window) {
        onDispose { window?.setKeyboardState(SOFT_INPUT_STATE_UNSPECIFIED) }
    }
}

private fun Window.setKeyboardState(state: Int) = setSoftInputMode(attributes.softInputMode and SOFT_INPUT_MASK_ADJUST or state)
