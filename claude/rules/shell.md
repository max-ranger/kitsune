---
paths:
  - "**/*.sh"
  - "**/*.ps1"
  - "**/git-hooks/**"
---
# Shell scripts

An install script that copies into or removes from a folder checks the folder and each file for a link first, and never writes or removes through one. The test looks at the folder's own name: `[ -L ]` does not see the link in `link/` or `link/.`, so the script first cuts every slash at the end of the path and refuses a last part of `.` or `..`. It replaces a file by copying to a temporary name in the same folder and moving that over the old file, so a failed copy leaves the old file in place. Config that points at those files is set only after every copy succeeded.

The shell and the tools a script calls can print a path in their own error messages, and they do not escape it. A script whose messages go through the escaping helper (`simplicity.md`) closes this once, at its top, with `exec 3>&2 2>/dev/null`, and only its own lines go to descriptor 3. It does not silence one command at a time. An error text it needs is captured and goes through the helper, and a program whose output the user should see runs with `2>&3`. An exit other than 0 that printed no line prints one of the script's own.
