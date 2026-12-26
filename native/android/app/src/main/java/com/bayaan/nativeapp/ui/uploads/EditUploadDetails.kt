package com.bayaan.nativeapp.ui.uploads

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
internal fun rememberUploadsRepository(engine: BayaanEngine): UploadsRepository {
    val context = LocalContext.current
    return remember(engine, context) { RustUploadsRepository(engine, context.filesDir) }
}

/** Edits the surah, reciter and other details of [upload], and stays open until they are saved. */
@Composable
internal fun EditUploadDetails(
    upload: UserUpload,
    repository: UploadsRepository,
    onSaved: () -> Unit,
    onDismiss: () -> Unit,
    onDelete: (() -> Unit)? = null,
) {
    val scope = rememberCoroutineScope()
    val strings = LocalBayaanStrings.current
    var hasFailed by remember { mutableStateOf(false) }
    var isSaving by remember { mutableStateOf(false) }
    OrganizeRecitationSheet(
        upload = upload,
        repository = repository,
        onDismiss = onDismiss,
        onSave = { draft ->
            // A second tap while saving must not create a new custom reciter twice.
            if (!isSaving) {
                isSaving = true
                hasFailed = false
                scope.launch {
                    val isSaved = withContext(Dispatchers.IO) {
                        runCatching { repository.organizeUpload(upload.id, draft) }.isSuccess
                    }
                    isSaving = false
                    // Left open when it was not saved, so that nothing typed is lost.
                    if (isSaved) onSaved() else hasFailed = true
                }
            }
        },
        onDelete = onDelete,
        errorMessage = if (hasFailed) strings.get("content:errors.unexpected") else null,
    )
}
