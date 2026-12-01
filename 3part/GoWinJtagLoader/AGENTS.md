# Project instructions

- Use Simplified Chinese for user-facing project notes by default.
- Check `git status` before edits and preserve existing user changes.
- Keep reusable USER1/USER2 RTL separate from the Gowin PHY and Tang Nano 4K/SERV integration.
- Put automation scripts in `script/`, RTL in `servant/`, testbenches in `bench/`, and durable notes in `doc/`.
- For RTL changes, run the focused Verilator simulation; distinguish simulation, synthesis/P&R, and physical-board validation in reports.
- Board scripts can program FPGA SRAM and write the SERV on-chip RAM. Never write Flash unless the user explicitly asks.
- Do not add generated `build/` output, Python caches, or external reference PDFs to Git.
- Maintain this project's own `VERSION`; for each completed release, increment its patch version, commit locally, create a matching `vX.Y.Z` tag, and archive tracked source under `dist/vX.Y.Z/` with SHA-256 and release notes. Exclude `build/`, `.git/`, and nested `dist/` from source archives.
- Do not push or publish without an explicit request.
