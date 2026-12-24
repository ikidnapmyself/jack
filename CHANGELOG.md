# Changelog

Each release has a section headed `## [X.Y.Z] - YYYY-MM-DD`. The release workflow publishes that section as the GitHub release notes. A section dated `Unreleased` isn't ready to tag.

## [0.1.0] - Unreleased

First release.

### Themes

- `port`: list TCP listeners and kill whatever holds a port, SIGTERM then SIGKILL. `port exposed` shows which ports listen beyond this machine, including the ones Docker publishes, and `port probe` tests a port from outside. Neither needs sudo.
- `docker`: stop, remove and prune containers, list and restart compose services. Supports the compose v2 plugin.
- `clean`: purge pip, yarn, pnpm, uv, composer, go, npm, docker, brew, xcode, apt, journal, snap, gradle, maven and cargo caches, plus the browsers Playwright, Cypress and Puppeteer download. `clean list` shows which can run here, `clean all` runs the safe ones.
- `cron`: crontab jobs with next run times, and their log files.
- `mem`: read-only swap, RAM and top-memory checks with a verdict.
- `mac` and `ubuntu`: OS chores like flushing DNS, SSH keys, big files and mounts. Each only shows up on its own OS.
- `cheat`: every action with a description, and plain-language explanations of what each one does and whether it's safe.

### Everything else

- `curl | sh` and `wget | sh` installer that never uses sudo or edits shell rc files, with `--uninstall`.
- zsh and bash completion with `jack completion zsh|bash`.
- Optional tuin UI with arrow-key menus, pickers, spinners and confirm prompts. The download is pinned and checksum-verified.
- Destructive actions confirm first and accept `-y`. Actions that need root print the `sudo jack ...` line instead of calling sudo.
- Machine interface: `jack __meta` and `jack __pick` describe themes and actions as JSON, and `JACK_FORMAT=json` turns action output into JSON blocks.
- `jack --version`.
