package com.atom.eval.data

import android.content.Context
import android.util.Log
import androidx.core.content.edit
import eval.bridge.SheetLibrary
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

/** Why the app shows « Enregistrement impossible ». */
enum class StorageProblem {
    /** Nothing can be saved since the launch: the sheets live in memory only. */
    Unavailable,
    /** The latest changes could not be written; the app tries again by itself. */
    WriteFailed,
}

/** A constant or unit of Références added to a sheet, told with « Voir », as on iOS. */
data class SheetAddition(val sheetId: String, val sheetTitle: String, val name: String)

/**
 * The sheets of this device, opened once for the whole app. The library is read
 * from disk on [Dispatchers.IO] at launch, then used from the main thread only, as
 * the bridge requires; its files are written on [Dispatchers.IO].
 *
 * Compose cannot observe the Swift library: whoever changes it, through the library
 * or an editor, calls [changed], so that the screens read it again and the files
 * are written after a pause.
 */
class SheetStore(context: Context) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val appContext = context.applicationContext
    private val preferences = appContext.getSharedPreferences("app", Context.MODE_PRIVATE)
    private val _library = MutableStateFlow<SheetLibrary?>(null)
    private val _changes = MutableStateFlow(0L)
    private val _outsideChanges = MutableStateFlow(0L)
    private val _storageProblem = MutableStateFlow<StorageProblem?>(null)
    private val _sheetRequest = MutableStateFlow<String?>(null)
    private var pendingWrite: Job? = null
    /** A failure is told once, until a write succeeds. */
    private var hasToldFailure = false

    /** Null while the sheets are read, a moment at launch. */
    val library: StateFlow<SheetLibrary?> = _library.asStateFlow()

    /** Counts the calls to [changed]: screens read the library again when it moves. */
    val changes: StateFlow<Long> = _changes.asStateFlow()

    /** Counts the changes that an open sheet did not make itself, such as its new title in the list. */
    val outsideChanges: StateFlow<Long> = _outsideChanges.asStateFlow()

    val storageProblem: StateFlow<StorageProblem?> = _storageProblem.asStateFlow()

    /** A sheet to show in the Calcul tab, until [sheetRequestShown]. */
    val sheetRequest: StateFlow<String?> = _sheetRequest.asStateFlow()

    /** The sheet the app last showed, restored at the next launch as iOS @SceneStorage. */
    var lastOpenedSheetId: String?
        get() = preferences.getString(LAST_OPENED_SHEET, null)
        set(value) { preferences.edit { putString(LAST_OPENED_SHEET, value) } }

    init {
        scope.launch {
            val library = withContext(Dispatchers.IO) {
                SheetLibrary(File(appContext.filesDir, "Sheets").path)
            }
            if (library.isStorageUnavailable) tell(StorageProblem.Unavailable)
            _library.value = library
        }
    }

    /** The library, for screens shown once it is loaded, such as the Calcul tab. */
    fun requireLibrary(): SheetLibrary = checkNotNull(_library.value) { "The sheets are not loaded yet" }

    /**
     * Call on the main thread after any change made through the library or an
     * editor, an evaluation included: lists refresh, and pending files are written
     * [SheetLibrary.writeDelayMillis] after the last change.
     */
    fun changed() {
        _changes.update { it + 1 }
        val library = _library.value ?: return
        if (library.hasPendingWrites) scheduleWrite(library, SheetLibrary.writeDelayMillis)
    }

    /** [changed], for a change that the screen of an open sheet cannot know of. */
    fun changedOutside() {
        _outsideChanges.update { it + 1 }
        changed()
    }

    /** Writes the pending changes now, when the app leaves the foreground. */
    fun flush() {
        val library = _library.value ?: return
        pendingWrite?.cancel()
        pendingWrite = scope.launch { write(library) }
    }

    fun dismissStorageProblem() {
        _storageProblem.value = null
    }

    /** Opens every sheet again, in the language that the engine now has. */
    fun readAgain() {
        val library = _library.value ?: return
        library.closeEditors()
        changedOutside()
    }

    /**
     * « Ajouter à la feuille », from Références: appends a line that asks for the value of
     * [formula] to the sheet last shown, else to the most recent one, else to a new sheet.
     */
    fun addReferenceToSheet(formula: String, name: String): SheetAddition? {
        val library = _library.value ?: return null
        val target = lastOpenedSheetId?.takeIf(library::contains) ?: library.mostRecentSheetId ?: library.createSheet()
        val editor = library.openEditor(target) ?: return null
        editor.appendFormula(formula)
        changedOutside()
        return SheetAddition(target, editor.title, name)
    }

    /** Asks the Calcul tab to show a sheet, as « Voir » after « Ajouter à la feuille ». */
    fun requestSheet(id: String) {
        _sheetRequest.value = id
    }

    fun sheetRequestShown() {
        _sheetRequest.value = null
    }

    private fun scheduleWrite(library: SheetLibrary, delayMillis: Long) {
        pendingWrite?.cancel()
        pendingWrite = scope.launch {
            delay(delayMillis)
            write(library)
        }
    }

    /** A write that has started finishes, even if a newer change cancels its job. What failed is tried again. */
    private suspend fun write(library: SheetLibrary) {
        if (withContext(Dispatchers.IO + NonCancellable) { library.flush() }) {
            hasToldFailure = false
            if (_storageProblem.value == StorageProblem.WriteFailed) _storageProblem.value = null
        } else {
            Log.w("Eval", "A sheet could not be written")
            tell(StorageProblem.WriteFailed)
        }
        val retryDelay = library.retryDelayMillis
        if (retryDelay > 0) scheduleWrite(library, retryDelay)
    }

    private fun tell(problem: StorageProblem) {
        if (hasToldFailure) return
        hasToldFailure = true
        _storageProblem.value = problem
    }

    private companion object {
        const val LAST_OPENED_SHEET = "eval.selectedSheetID"
    }
}
