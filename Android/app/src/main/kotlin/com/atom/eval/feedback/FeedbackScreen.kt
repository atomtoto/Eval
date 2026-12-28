package com.atom.eval.feedback

import android.net.Uri
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.atom.eval.R
import com.atom.eval.ui.SectionHeader
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.openLink
import com.atom.eval.ui.sendEmail
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

private const val FORMSPREE_ENDPOINT = "https://formspree.io/f/mrpqrgag"
private const val SUPPORT_EMAIL = "atom.dejonghe@ecomail.fr"
private const val GITHUB_REPOSITORY = "atomtoto/Eval"

private enum class FeedbackOutcome { None, Success, Failure }

/**
 * « Commentaires », as the shared feedback form of iOS: a message and an optional
 * reply address sent to Formspree, with a GitHub issue and an email as other ways
 * to send the same message.
 */
@Composable
fun FeedbackScreen(contentPadding: PaddingValues) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var message by rememberSaveable { mutableStateOf("") }
    var email by rememberSaveable { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var outcome by rememberSaveable { mutableStateOf(FeedbackOutcome.None) }
    var linkFailed by remember { mutableStateOf(false) }
    val emailSubject = stringResource(R.string.feedback_subject)

    LazyColumn(Modifier.fillMaxSize().imePadding(), contentPadding = contentPadding) {
        item {
            Column(
                Modifier.padding(horizontal = 16.dp, vertical = 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                OutlinedTextField(
                    value = message,
                    onValueChange = {
                        message = it
                        outcome = FeedbackOutcome.None
                    },
                    label = { Text(stringResource(R.string.feedback_your_message)) },
                    minLines = 5,
                    maxLines = 10,
                    enabled = !sending,
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = email,
                    onValueChange = { email = it },
                    label = { Text(stringResource(R.string.feedback_email)) },
                    singleLine = true,
                    enabled = !sending,
                    keyboardOptions = KeyboardOptions(
                        keyboardType = KeyboardType.Email,
                        capitalization = KeyboardCapitalization.None,
                    ),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }
        item {
            Text(
                stringResource(R.string.feedback_fields_footer),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }

        item {
            Column(
                Modifier.padding(horizontal = 16.dp, vertical = 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Button(
                    onClick = {
                        val sent = message
                        outcome = FeedbackOutcome.None
                        sending = true
                        scope.launch {
                            val accepted = sendFeedback(sent, email)
                            sending = false
                            outcome = if (accepted) FeedbackOutcome.Success else FeedbackOutcome.Failure
                            if (accepted && message == sent) message = ""
                        }
                    },
                    enabled = message.isNotBlank() && !sending,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    if (sending) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(18.dp),
                            strokeWidth = 2.dp,
                            color = LocalContentColor.current,
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.feedback_sending))
                    } else {
                        Text(stringResource(R.string.feedback_send))
                    }
                }
                when (outcome) {
                    FeedbackOutcome.Success -> OutMessage(
                        icon = Icons.Outlined.CheckCircle,
                        text = stringResource(R.string.feedback_sent),
                        tint = MaterialTheme.colorScheme.primary,
                    )
                    FeedbackOutcome.Failure -> OutMessage(
                        icon = Icons.Outlined.Warning,
                        text = stringResource(R.string.feedback_failed),
                        tint = MaterialTheme.colorScheme.error,
                    )
                    FeedbackOutcome.None -> Unit
                }
            }
        }

        item { SectionHeader(stringResource(R.string.feedback_other_ways)) }
        item {
            ListItem(
                headlineContent = { Text(stringResource(R.string.feedback_github_issue)) },
                trailingContent = { Icon(Icons.AutoMirrored.Outlined.OpenInNew, contentDescription = null) },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                modifier = Modifier.clickable(enabled = !sending) {
                    if (!context.openLink(Uri.parse(githubIssueUrl(message)))) linkFailed = true
                },
            )
        }
        item {
            ListItem(
                headlineContent = { Text(stringResource(R.string.feedback_email_action)) },
                trailingContent = { Icon(Icons.Outlined.Mail, contentDescription = null) },
                colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                modifier = Modifier.clickable(enabled = !sending) {
                    if (!context.sendEmail(SUPPORT_EMAIL, emailSubject, message)) linkFailed = true
                },
            )
        }
        item {
            Text(
                stringResource(R.string.feedback_github_footer),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 16.dp),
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
private fun OutMessage(icon: ImageVector, text: String, tint: Color) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        Text(text, color = tint)
    }
}

private fun githubIssueUrl(message: String): String =
    "https://github.com/$GITHUB_REPOSITORY/issues/new?title=Feedback&body=${Uri.encode(message)}"

/** Sends the message to Formspree; false when it was not accepted. */
private suspend fun sendFeedback(message: String, email: String): Boolean = withContext(Dispatchers.IO) {
    try {
        val connection = URL(FORMSPREE_ENDPOINT).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.connectTimeout = 15_000
            connection.readTimeout = 15_000
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("Accept", "application/json")
            val fields = JSONObject().put("message", message)
            val replyAddress = email.trim()
            if (replyAddress.isNotEmpty()) fields.put("email", replyAddress)
            connection.outputStream.use { it.write(fields.toString().toByteArray()) }
            connection.responseCode in 200..299
        } finally {
            connection.disconnect()
        }
    } catch (_: Exception) {
        false
    }
}
