# Opening ABKI in Xcode (from GitHub)

All app sources, the **Xcode project**, **shared scheme**, and **StoreKit** config are on `main` at [github.com/msy79c97zp-cyber/ABKI](https://github.com/msy79c97zp-cyber/ABKI).

## Clone inside Xcode

1. **Xcode** → **File** → **Clone Repository…**
2. URL: `https://github.com/msy79c97zp-cyber/ABKI.git`
3. Sign in with a GitHub account that has access to the private repo.
4. Choose a local folder → **Clone**.
5. Open **`BudgetKiller.xcodeproj`** (not the workspace unless you add one later).
6. Scheme: **BudgetKiller** → run on an **iOS 17+** simulator.

## Clone with Terminal, open in Xcode

```bash
git clone https://github.com/msy79c97zp-cyber/ABKI.git
cd ABKI
open BudgetKiller.xcodeproj
```

Use GitHub CLI credentials if prompted:

```bash
gh auth login
git -c credential.helper='!gh auth git-credential' clone https://github.com/msy79c97zp-cyber/ABKI.git
```

## What is in the repo for Xcode

| Path | Purpose |
|------|---------|
| `BudgetKiller.xcodeproj/` | Project + **shared** scheme `BudgetKiller` |
| `BudgetKiller/` | SwiftUI app sources + `Assets.xcassets` |
| `Products.storekit` | StoreKit configuration (Silver tier preview) |
| `BudgetKillerTests/` / `BudgetKillerUITests/` | Test targets |
| `ci_scripts/ci_post_clone.sh` | Xcode Cloud hook (no codegen; validates layout) |

User-specific Xcode state (`xcuserdata/`, `*.xcuserstate`) is **gitignored** and is not required to build.

## Xcode Cloud (optional CI)

1. Open the project in Xcode on a Mac signed into the **same Apple Developer team** as the app.
2. **Product** → **Xcode Cloud** → **Create Workflow…** (or manage in App Store Connect).
3. Select the connected **GitHub** repository **`msy79c97zp-cyber/ABKI`**, branch **`main`**.
4. Use scheme **BudgetKiller**, platform **iOS**, action **Build** (or **Test**).
5. The committed `ci_scripts/ci_post_clone.sh` runs automatically after clone.

David must link the GitHub repo in **App Store Connect → Xcode Cloud** the first time; collaborators with Admin access can edit workflows afterward.

## Local build check

```bash
xcodebuild -scheme BudgetKiller -destination 'generic/platform=iOS Simulator' build
```

If macOS reports an unaccepted Xcode license, run once: `sudo xcodebuild -license accept`.

## Signing

- **Simulator:** default signing is enough.
- **Device / TestFlight:** set **Signing & Capabilities** to your team; bundle ID `com.david.BudgetKiller` must match provisioning.