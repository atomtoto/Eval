package com.atom.eval.help

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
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
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.atom.eval.R
import com.atom.eval.ui.BackButton
import com.atom.eval.ui.FullScreenDialog
import com.atom.eval.ui.NoSearchResults
import com.atom.eval.ui.SearchField
import com.atom.eval.ui.SectionHeader
import com.atom.eval.ui.icons.MaterialSymbols as Icons
import com.atom.eval.ui.icons.MaterialSymbols.AutoMirrored.Outlined.KeyboardArrowRight
import com.atom.eval.ui.icons.MaterialSymbols.Outlined.Close
import com.atom.eval.ui.rememberSearchListState
import eval.bridge.NumberText

/** « Utiliser Eval », as a full-screen dialog (iOS HelpView): an index to browse or to search, and a page for each topic. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HelpDialog(onDismiss: () -> Unit) {
    var topic by rememberSaveable { mutableStateOf<HelpTopic?>(null) }
    var query by rememberSaveable { mutableStateOf("") }
    // Kept while a topic is read.
    val indexState = rememberLazyListState()
    val resultsState = rememberSearchListState(query)

    FullScreenDialog(onDismissRequest = { if (topic == null) onDismiss() else topic = null }) {
        val shown = topic
        Scaffold(
            topBar = {
                TopAppBar(
                    title = {
                        Text(
                            stringResource(shown?.title ?: R.string.help_title),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            autoSize = TextAutoSize.StepBased(16.sp, MaterialTheme.typography.titleLarge.fontSize),
                        )
                    },
                    navigationIcon = {
                        if (shown != null) {
                            BackButton { topic = null }
                        } else {
                            IconButton(onClick = onDismiss) {
                                Icon(Icons.Outlined.Close, contentDescription = stringResource(R.string.close))
                            }
                        }
                    },
                )
            },
        ) { padding ->
            if (shown != null) {
                TopicPage(shown, padding)
            } else {
                Column(Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).imePadding()) {
                    SearchField(
                        query = query,
                        onQueryChange = { query = it },
                        placeholder = stringResource(R.string.help_search),
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 8.dp),
                    )
                    if (query.isBlank()) Index(indexState) { topic = it } else Results(query, resultsState) { topic = it }
                }
            }
        }
    }
}

@Composable
private fun Index(state: LazyListState, onOpen: (HelpTopic) -> Unit) {
    LazyColumn(Modifier.fillMaxSize(), state = state, contentPadding = PaddingValues(bottom = 16.dp)) {
        for (section in HelpSection.entries) {
            item(key = section.name) { SectionHeader(stringResource(section.title)) }
            items(section.topics.asList(), key = { it.name }) { TopicRow(it, passage = null, onOpen) }
        }
    }
}

@Composable
private fun Results(query: String, state: LazyListState, onOpen: (HelpTopic) -> Unit) {
    val resources = LocalResources.current
    val results = remember(query, resources) { searchHelp(query, resources) }
    if (results.isEmpty()) {
        NoSearchResults(query)
        return
    }
    LazyColumn(Modifier.fillMaxSize(), state = state, contentPadding = PaddingValues(bottom = 16.dp)) {
        items(results, key = { it.topic.name }) { TopicRow(it.topic, it.passage, onOpen) }
    }
}

@Composable
private fun TopicRow(topic: HelpTopic, passage: String?, onOpen: (HelpTopic) -> Unit) {
    ListItem(
        headlineContent = { Text(stringResource(topic.title)) },
        supportingContent = passage?.let { { Text(it, maxLines = 3, overflow = TextOverflow.Ellipsis) } },
        trailingContent = { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null) },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = Modifier.clickable { onOpen(topic) },
    )
}

@Composable
private fun TopicPage(topic: HelpTopic, contentPadding: PaddingValues) {
    LazyColumn(
        Modifier.fillMaxSize().padding(contentPadding),
        contentPadding = PaddingValues(bottom = 24.dp),
    ) {
        items(topic.items.asList()) { Item(it) }
    }
}

@Composable
private fun Item(item: HelpItem) {
    val modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)
    when (item) {
        is HelpItem.Paragraph -> Text(stringResource(item.text), modifier = modifier)
        is HelpItem.Example -> Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            // The decimals of the examples are those of the language.
            SelectionContainer { Text(NumberText.example(item.source), fontFamily = FontFamily.Monospace) }
            Text(
                stringResource(item.explanation),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        is HelpItem.Notation -> ListItem(
            headlineContent = { Text(stringResource(item.kind)) },
            supportingContent = { Text(item.signs, fontFamily = FontFamily.Monospace) },
            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        )
    }
}
