on open fileList
	set args to ""
	repeat with f in fileList
		set args to args & " " & quoted form of POSIX path of (f as alias)
	end repeat
	do shell script (quoted form of (POSIX path of (path to resource "mdpreview-helper"))) & args
end open

on run
	display alert "MD Preview" message "Open or drop a Markdown file with this app to preview it in mde.html."
end run

