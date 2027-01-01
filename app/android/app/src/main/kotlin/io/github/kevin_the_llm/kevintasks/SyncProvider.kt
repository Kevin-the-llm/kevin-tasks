package io.github.kevin_the_llm.kevintasks

import android.content.ContentProvider
import android.content.ContentValues
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process

/**
 * Lets the Kevin app say that there is news at home, so that a reminder for in five
 * minutes rings on time. It gives nothing away: the answer is always empty.
 */
class SyncProvider : ContentProvider() {
    override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        val context = requireNotNull(context)
        // Android checks no permission for call(), so this is the only check.
        val signatures =
            context.packageManager.checkSignatures(Binder.getCallingUid(), Process.myUid())
        if (signatures != PackageManager.SIGNATURE_MATCH) {
            throw SecurityException("Only apps signed with the same key may ask")
        }
        require(method == "sync") { "Unknown question" }
        TasksEngine.syncAndWait(context)
        return Bundle.EMPTY
    }

    override fun onCreate() = true

    // There are no rows here: everything goes through call().
    override fun query(
        uri: Uri,
        projection: Array<String>?,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun getType(uri: Uri): String? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?) = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<String>?,
    ) = 0
}
