---
paths:
  - "**/*.sh"
  - "**/*.ps1"
  - "**/git-hooks/**"
---
# Shell scripts

An install script that copies into or removes from a folder checks the folder and each file for a link first, and never writes or removes through one. It replaces a file by copying to a temporary name in the same folder and moving that over the old file, so a failed copy leaves the old file in place. Config that points at those files is set only after every copy succeeded.
