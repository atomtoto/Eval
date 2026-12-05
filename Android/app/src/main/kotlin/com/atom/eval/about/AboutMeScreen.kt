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
import java.util.Locale

private const val GITHUB = "https://github.com/atomtoto"
private const val INSTAGRAM = "https://www.instagram.com/atom_2jong/"
private const val TWITTER = "https://x.com/atom_2jong"
private const val BETTER_YOUTUBE = "https://github.com/atomtoto/Better-YouTube"
private const val BMS_PILOT = "https://github.com/atomtoto/BMS-Pilot"
private const val REFINE = "https://github.com/atomtoto/Refine"
private const val PORTFOLIO_FRENCH = "https://atom.craft.me/portfolio-cv"
private const val PORTFOLIO_ENGLISH = "https://atom.craft.me/portfolio-cv/en"

/**
 * « À propos de moi », as the shared About Me page of iOS: who Atom is, the
 * landscape, the links, the other apps and the way to the feedback form.
 */
@Composable
fun AboutMeScreen(contentPadding: PaddingValues, onFeedback: () -> Unit) {
    val context = LocalContext.current
    val dark = isSystemInDarkTheme()
    val portfolio = remember { if (Locale.getDefault().language == "fr") PORTFOLIO_FRENCH else PORTFOLIO_ENGLISH }
    var linkFailed by remember { mutableStateOf(false) }
    fun open(url: String) {
        if (!context.openLink(Uri.parse(url))) linkFailed = true
    }

    LazyColumn(Modifier.fillMaxSize(), contentPadding = contentPadding) {
        item { Bio() }
        item { Landscape(dark) }

        item { SectionHeader(stringResource(R.string.find_me_online)) }
        item {
            LinkRow(
                text = stringResource(R.string.portfolio),
                supporting = portfolio.removePrefix("https://"),
                onClick = { open(portfolio) },
            )
        }
        item {
            LinkRow(
                text = "GitHub · atomtoto",
                leading = { Icon(painterResource(R.drawable.ic_github), contentDescription = null) },
                onClick = { open(GITHUB) },
            )
        }
        item { LinkRow("Instagram · @atom_2jong", onClick = { open(INSTAGRAM) }) }
        item { LinkRow("Twitter · @atom_2jong", onClick = { open(TWITTER) }) }

        item { SectionHeader(stringResource(R.string.my_other_apps)) }
        item {
            OtherApp(
                name = "Better YouTube",
                description = R.string.better_youtube_description,
                icon = R.drawable.app_icon_better_youtube,
                onClick = { open(BETTER_YOUTUBE) },
            )
        }
        item {
            OtherApp(
                name = "BMS Pilot",
                description = R.string.bms_pilot_description,
                icon = R.drawable.app_icon_bms_pilot,
                onClick = { open(BMS_PILOT) },
            )
        }
        item {
            OtherApp(
                name = "Refine",
                description = R.string.refine_description,
                icon = R.drawable.app_icon_refine,
                onClick = { open(REFINE) },
            )
        }

        item {
            Text(
                stringResource(R.string.about_thanks, stringResource(R.string.app_name)),
                modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 24.dp, bottom = 8.dp),
            )
        }
        item {
            ListItem(
                headlineContent = { Text(stringResource(R.string.say_hello)) },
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
private fun Bio() {
    Column(
        Modifier.padding(horizontal = 16.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("🤝", style = MaterialTheme.typography.titleLarge)
            Spacer(Modifier.width(8.dp))
            Text(
                stringResource(R.string.about_greeting),
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.SemiBold),
                color = MaterialTheme.colorScheme.primary,
            )
        }
        Text(stringResource(R.string.about_bio, stringResource(R.string.app_name)))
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
private fun LinkRow(
    text: String,
    onClick: () -> Unit,
    supporting: String? = null,
    leading: (@Composable () -> Unit)? = null,
) {
    ListItem(
        headlineContent = { Text(text) },
        supportingContent = if (supporting != null) {
            { Text(supporting) }
        } else {
            null
        },
        leadingContent = leading,
        trailingContent = { Icon(Icons.AutoMirrored.Outlined.OpenInNew, contentDescription = null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.clickable(onClick = onClick),
    )
}

@Composable
private fun OtherApp(name: String, description: Int, icon: Int, onClick: () -> Unit) {
    ListItem(
        headlineContent = { Text(name) },
        supportingContent = { Text(stringResource(description)) },
        leadingContent = {
            Image(
                painterResource(icon),
                contentDescription = null,
                modifier = Modifier.size(40.dp),
            )
        },
        trailingContent = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.clickable(onClick = onClick),
    )
}
