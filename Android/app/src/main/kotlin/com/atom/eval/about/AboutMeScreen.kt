package com.atom.eval.about

import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.atom.eval.R
import com.atom.eval.ui.SectionHeader
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.openLink

/**
 * « À propos de moi », as the shared About Me page of iOS. The wording comes from
 * [aboutMeContent], which Scripts/sync-about-me.py generates from Atom-Shared; the
 * layout is Android's own: the landscape, one row per link and per app.
 */
@Composable
fun AboutMeScreen(contentPadding: PaddingValues, onFeedback: () -> Unit) {
    val context = LocalContext.current
    val content = aboutMeContent(stringResource(R.string.language_code))
    val dark = isSystemInDarkTheme()
    var linkFailed by remember { mutableStateOf(false) }
    fun openUrl(url: String) {
        if (!context.openLink(Uri.parse(url))) linkFailed = true
    }

    LazyColumn(Modifier.fillMaxSize(), contentPadding = contentPadding) {
        item { Bio(content) }
        item { Landscape(dark) }

        item { SectionHeader(content.linksHeader) }
        for (link in content.links) {
            item(key = link.url) {
                LinkRow(link.label) { openUrl(link.url) }
            }
        }

        item { SectionHeader(content.appsHeader) }
        for (app in content.apps) {
            item(key = app.url) {
                OtherApp(app, iconFor(app.name)) { openUrl(app.url) }
            }
        }

        item {
            Text(
                content.thanks,
                modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 24.dp, bottom = 8.dp),
            )
        }
        item {
            ListItem(
                headlineContent = { Text(content.feedback) },
                trailingContent = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null) },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                modifier = Modifier.clickable(onClick = onFeedback),
            )
        }
    }

    if (linkFailed) {
        AlertDialog(
            onDismissRequest = { linkFailed = false },
            confirmButton = {
                TextButton(onClick = { linkFailed = false }) { Text(stringResource(R.string.ok)) }
            },
            title = { Text(stringResource(R.string.feedback_link_error_title)) },
            text = { Text(stringResource(R.string.feedback_link_error_message)) },
        )
    }
}

@Composable
private fun Bio(content: AboutMeContent) {
    Column(
        Modifier.padding(horizontal = 16.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            content.greetingEmoji?.let { emoji ->
                Text(emoji, style = MaterialTheme.typography.titleLarge)
                Spacer(Modifier.width(8.dp))
            }
            Text(
                content.greeting,
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.SemiBold),
                color = MaterialTheme.colorScheme.primary,
            )
        }
        Text(content.introduction)
    }
}

/** The landscape keeps the night skyline in frame, and centres the clouds on the ridge. */
@Composable
private fun Landscape(dark: Boolean) {
    Image(
        painterResource(R.drawable.about_me_landscape),
        contentDescription = null,
        contentScale = ContentScale.Crop,
        alignment = if (dark) Alignment.BottomCenter else Alignment.Center,
        modifier = Modifier
            .fillMaxWidth()
            .aspectRatio(3f),
    )
}

@Composable
private fun LinkRow(text: String, onClick: () -> Unit) {
    ListItem(
        headlineContent = { Text(text) },
        trailingContent = { Icon(Icons.AutoMirrored.Outlined.OpenInNew, contentDescription = null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.clickable(onClick = onClick),
    )
}

@Composable
private fun OtherApp(app: AboutMeAppLink, icon: Int?, onClick: () -> Unit) {
    ListItem(
        headlineContent = { Text(app.name) },
        supportingContent = { Text(app.description) },
        leadingContent = if (icon != null) {
            {
                Image(
                    painterResource(icon),
                    contentDescription = null,
                    modifier = Modifier.size(40.dp),
                )
            }
        } else {
            null
        },
        trailingContent = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.clickable(onClick = onClick),
    )
}

/** The icon that ships with the app for each of Atom's other apps; null for a new one. */
private fun iconFor(name: String): Int? = when (name) {
    "Better YouTube" -> R.drawable.app_icon_better_youtube
    "BMS Pilot" -> R.drawable.app_icon_bms_pilot
    "Refine" -> R.drawable.app_icon_refine
    else -> null
}
