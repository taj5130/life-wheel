package com.lifewheel.app.backup

import java.io.File

/** Finds a file under spec/ in the repository (read in place, never copied). */
object SpecFiles {
    fun file(name: String): File {
        val candidates = mutableListOf<File>()
        System.getProperty("lifewheel.repoRoot")?.let { candidates += File(it, "spec/$name") }
        // Walk up from the working directory (android/app when run by Gradle).
        var dir: File? = File(System.getProperty("user.dir") ?: ".").absoluteFile
        while (dir != null) {
            candidates += File(dir, "spec/$name")
            dir = dir.parentFile
        }
        return candidates.firstOrNull { it.isFile }
            ?: error("spec/$name not found; looked in:\n" + candidates.joinToString("\n"))
    }

    fun exportExample(): String = file("export-example.json").readText()
}
