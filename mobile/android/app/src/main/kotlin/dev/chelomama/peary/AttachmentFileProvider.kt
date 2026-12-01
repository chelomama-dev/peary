package dev.chelomama.peary

import androidx.core.content.FileProvider

/**
 * Lends a downloaded attachment to the PDF app that opens it. A class of our
 * own, so that it doesn't clash with the FileProvider of any plugin.
 */
class AttachmentFileProvider : FileProvider()
