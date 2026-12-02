# ABKI (BudgetKiller)

Native iOS wealth-tracking app built with **SwiftUI**, **SwiftData**, and **Charts**. User-facing brand: **ABKI**. Xcode project name and bundle identifiers retain **BudgetKiller** for schema and App Store continuity.

**Repository:** [github.com/msy79c97zp-cyber/ABKI](https://github.com/msy79c97zp-cyber/ABKI)

## Quick start

1. Read **[COLLABORATOR_HANDOFF.md](COLLABORATOR_HANDOFF.md)** — build steps, architecture, what is done, and what is pending.
2. To open from GitHub in **Xcode**, see **[docs/XCODE_SETUP.md](docs/XCODE_SETUP.md)**.
3. Open `BudgetKiller.xcodeproj` in **Xcode 16+** on **macOS**.
3. Build and run scheme **BudgetKiller** on an iOS **17.0+** Simulator or device.

```bash
xcodebuild -scheme BudgetKiller -destination 'generic/platform=iOS Simulator' build
```

If the system `git` or `xcodebuild` reports an Xcode license error, accept the license once:

```bash
sudo xcodebuild -license accept
```

Use Command Line Tools git if needed:

```bash
export GIT=/Library/Developer/CommandLineTools/usr/bin/git
```

## License

Proprietary — David / ABKI. Collaborators need explicit access from the repo owner.