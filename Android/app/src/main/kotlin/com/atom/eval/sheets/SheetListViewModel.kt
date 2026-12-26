package com.atom.eval.sheets

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider.AndroidViewModelFactory.Companion.APPLICATION_KEY
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.atom.eval.EvalApplication
import com.atom.eval.data.AppLanguage
import com.atom.eval.data.AppSettings
import com.atom.eval.data.SheetStore
import eval.bridge.DeletedSheet
import eval.bridge.SheetLibrary
import eval.bridge.SheetSummary
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A row of the list: title, modification date and first displayed result. */
data class SheetRowState(
    val id: String,
    val title: String,
    /** Milliseconds since 1970. */
    val modifiedAt: Long,
    /** « E = 1000 J », null while it is computed or when there is none. */
    val preview: String?,
    /** The preview as TalkBack reads it. */
    val spokenPreview: String?,
)

data class SheetListState(
    /** False for a moment at launch, while the sheets are read. */
    val isLoaded: Boolean = false,
    /** The search that the rows answer. */
    val query: String = "",
    /** The sheets matching the search, most recently modified first. */
    val rows: List<SheetRowState> = emptyList(),
    /** No sheet at all, whatever the search: « Aucune feuille ». */
    val isLibraryEmpty: Boolean = false,
    /** The sheets that this version of Eval cannot open, whose files it keeps. */
    val unreadableCount: Int = 0,
)

/** A row of « Supprimées récemment ». */
data class DeletedSheetState(
    val id: String,
    val title: String,
    /** What the sheet holds, to read it before restoring it. */
    val source: String,
    /** The days left before it is removed for good. */
    val remainingDays: Int,
)

data class ExampleCategoryState(val id: String, val title: String, val examples: List<ExampleState>)

data class ExampleState(val id: String, val title: String, val summary: String)

/**
 * The Calcul tab's list of sheets, as iOS SheetListView. Main thread, like the
 * library; the results shown in the rows are computed in the background.
 */
class SheetListViewModel(private val store: SheetStore, private val settings: AppSettings) : ViewModel() {
    /** The search, kept in Compose state so that the field follows typing at once. */
    var query by mutableStateOf("")
        private set

    private val library: SheetLibrary get() = store.requireLibrary()

    /** Previews of sheets that are not open, by id, each for one version of its sheet. */
    private val previews = MutableStateFlow<Map<String, Preview>>(emptyMap())
    private val evaluating = mutableSetOf<Pair<String, Version>>()
    private val previewEngine = Dispatchers.Default.limitedParallelism(1)

    /** What a preview depends on: the text of its sheet, and how values are written. */
    private data class Version(val modifiedAt: Long, val significantDigits: Int, val language: String)

    private data class Preview(val version: Version, val text: String?, val spoken: String?)

    /** One read of a summary: each property of a bridged object is a call into Swift. */
    private class Entry(val summary: SheetSummary, significantDigits: Int, language: String) {
        val id = summary.id
        val title = summary.title
        val modifiedAt = summary.modifiedAt
        val version = Version(modifiedAt, significantDigits, language)
        // An open sheet already has its results; others are evaluated in the background.
        val openPreview: Preview? = if (summary.isOpen) {
            summary.resultPreview().let { Preview(version, it?.text, it?.spoken) }
        } else null
    }

    private class Found(val query: String, val entries: List<Entry>)

    private val found: StateFlow<Found?> =
        combine(
            store.library, store.changes, snapshotFlow { query }, settings.significantDigits, AppLanguage.tag,
        ) { library, _, query, significantDigits, language ->
            library?.sheets(query)?.let { sheets -> Found(query, sheets.map { Entry(it, significantDigits, language) }) }
        }
            .onEach { found -> found?.entries?.forEach(::evaluatePreviewIfNeeded) }
            .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    val state: StateFlow<SheetListState> = combine(found, previews) { found, previews ->
        val library = store.library.value
        if (found == null || library == null) return@combine SheetListState()
        SheetListState(
            isLoaded = true,
            query = found.query,
            rows = found.entries.map { entry ->
                val preview = entry.openPreview ?: previews[entry.id]?.takeIf { it.version == entry.version }
                SheetRowState(entry.id, entry.title, entry.modifiedAt, preview?.text, preview?.spoken)
            },
            isLibraryEmpty = library.isEmpty,
            unreadableCount = library.damagedSheetCount + library.newerSheetCount,
        )
    }.stateIn(viewModelScope, SharingStarted.Eagerly, SheetListState())

    /** The sheet shown at launch: the most recent one. */
    val mostRecentSheetId: String? get() = store.library.value?.mostRecentSheetId

    /** « Supprimées récemment »: the sheets deleted in the last 30 days, latest first. */
    val deletedSheets: StateFlow<List<DeletedSheetState>> = store.changes
        .map { store.library.value?.deletedSheets().orEmpty().map { DeletedSheetState(it.id, it.title, it.source, it.remainingDays) } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(), emptyList())

    fun updateQuery(text: String) {
        query = text
    }

    fun contains(id: String): Boolean = store.library.value?.contains(id) ?: false

    fun createSheet(): String = library.createSheet().also { store.changed() }

    fun createSheetFromExample(id: String): String? = library.createSheetFromExample(id).also { store.changed() }

    /** « Titre – copie », listed first. */
    fun duplicateSheet(id: String): String? = library.duplicateSheet(id).also { store.changed() }

    /** An empty title restores the automatic one. */
    fun renameSheet(id: String, title: String) {
        library.renameSheet(id, title)
        store.changedOutside()
    }

    /** A new sheet that is left as it was created goes away, as an empty note; true when it did. */
    fun discardIfUntouched(id: String): Boolean =
        (store.library.value?.discardIfUntouched(id) ?: false).also { if (it) store.changed() }

    /** Deletes at once, as iOS: [restoreSheet] brings the sheet back, for 30 days. */
    fun deleteSheet(id: String): DeletedSheet? = library.deleteSheet(id).also { store.changed() }

    /** Brings back a deleted sheet and returns its id, null when it is no longer there to restore. */
    fun restoreSheet(sheet: DeletedSheet): String? = library.restoreSheet(sheet).also { store.changedOutside() }

    fun restoreDeletedSheet(id: String): String? =
        library.deletedSheets().firstOrNull { it.id == id }?.let(::restoreSheet)

    fun removeDeletedSheet(id: String) {
        library.removeDeletedSheet(id)
        store.changed()
    }

    fun removeAllDeletedSheets() {
        library.removeAllDeletedSheets()
        store.changed()
    }

    fun sheetTitle(id: String): String? = library.sheet(id)?.title

    /** The title and text of a sheet, for « Partager ». */
    fun sharedSheet(id: String): Pair<String, String>? = library.sheet(id)?.let { it.title to it.source }

    private fun evaluatePreviewIfNeeded(entry: Entry) {
        if (entry.openPreview != null || previews.value[entry.id]?.version == entry.version) return
        val key = entry.id to entry.version
        if (!evaluating.add(key)) return
        viewModelScope.launch {
            val preview = withContext(previewEngine) {
                entry.summary.resultPreview().let { Preview(entry.version, it?.text, it?.spoken) }
            }
            evaluating.remove(key)
            previews.update { previews ->
                val current = previews[entry.id]
                if (current != null && current.version.modifiedAt > entry.modifiedAt) previews
                else previews + (entry.id to preview)
            }
        }
    }

    companion object {
        val Factory = viewModelFactory {
            initializer {
                val app = this[APPLICATION_KEY] as EvalApplication
                SheetListViewModel(app.sheetStore, app.settings)
            }
        }
    }
}

/** The example sheets of « Nouvelle à partir d’un exemple », by domain, in the language of the app. */
fun exampleCategories(): List<ExampleCategoryState> =
    SheetLibrary.exampleCategories().map { category ->
        ExampleCategoryState(category.id, category.title, category.examples.map { ExampleState(it.id, it.title, it.summary) })
    }
