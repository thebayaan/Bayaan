package com.bayaan.nativeapp.ui.collection

import android.content.ActivityNotFoundException
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UploadImporter
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * "Upload Recitation" of the Add to Collection sheet (`utils/importAudio.ts`): returns the action that
 * opens the system audio picker, and shows the result of the import. Without an engine there is nothing
 * to import into, so the action is [onUnavailable].
 */
@Composable
internal fun rememberCollectionUploadPicker(
    engineProvider: (() -> BayaanEngine)?,
    documentsDir: File,
    onUnavailable: () -> Unit,
    onImported: () -> Unit,
): () -> Unit {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val scope = rememberCollectionScope()
    var importedNames by rememberSaveable { mutableStateOf<String?>(null) }

    fun showError(key: String) {
        val generic = strings.get("content:errors.unexpected", "An unexpected error occurred. Please try again.")
        Toast.makeText(context, strings.get(key, generic), Toast.LENGTH_LONG).show()
    }

    val picker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments(),
    ) { uris: List<Uri> ->
        if (uris.isEmpty() || engineProvider == null) return@rememberLauncherForActivityResult
        scope.launch {
            // Leaving the screen must not stop a copy halfway.
            val batch = withContext(NonCancellable + Dispatchers.IO) {
                UploadImporter(context, RustUploadsRepository(engineProvider(), documentsDir)).importUris(uris)
            }
            onImported()
            if (batch.imported.isNotEmpty()) {
                importedNames = batch.imported.joinToString("\n") { it.upload.originalFilename }
            } else {
                batch.failures.firstOrNull()?.let { showError(it.reasonKey) }
            }
        }
    }

    importedNames?.let { names ->
        val colors = Bayaan.colors
        AlertDialog(
            onDismissRequest = { importedNames = null },
            containerColor = colors.background,
            title = {
                Text(
                    text = strings.get("content:importAudio.fileImported", "File Imported"),
                    style = Bayaan.type.style(17f, FontWeight.Bold),
                    color = colors.text,
                )
            },
            text = {
                Text(
                    text = names,
                    style = Bayaan.type.style(14f, FontWeight.Normal, lineHeight = 20f),
                    color = colors.textSecondary,
                )
            },
            confirmButton = {
                TextButton(onClick = { importedNames = null }) {
                    Text(
                        text = strings.get("common:actions.done", "Done"),
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = colors.text,
                    )
                }
            },
        )
    }

    if (engineProvider == null) return onUnavailable
    return {
        try {
            picker.launch(arrayOf("audio/*"))
        } catch (_: ActivityNotFoundException) {
            showError("content:errors.unexpected")
        }
    }
}
