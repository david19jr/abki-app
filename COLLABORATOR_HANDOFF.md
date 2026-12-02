# ABKI (BudgetKiller) — Collaborator Build Handoff

This document helps a new engineer clone, build, and continue development on **ABKI**. It records what has been built, how the repo is wired to GitHub, and what remains open.

---

## 1. Product snapshot

| Item | Value |
|------|--------|
| **User-facing name** | ABKI (`INFOPLIST_KEY_CFBundleDisplayName`) |
| **Xcode project / target** | `BudgetKiller` |
| **Bundle ID** | `com.david.BudgetKiller` |
| **Marketing version** | 1.0.0 (`MARKETING_VERSION`) |
| **Build number** | 1 (`CURRENT_PROJECT_VERSION`) |
| **Minimum iOS** | 17.0 |
| **Stack** | SwiftUI, SwiftData, Charts, LocalAuthentication, StoreKit (`Products.storekit`) |
| **GitHub remote** | [https://github.com/msy79c97zp-cyber/ABKI](https://github.com/msy79c97zp-cyber/ABKI) (private) |
| **Default branch** | `main` |

**Naming rule:** Do not rename SwiftData model types, store paths, or `com.david.BudgetKiller` identifiers without an explicit migration plan—on-device data and previews depend on them.

---

## 2. Repository layout

```
BudgetKiller/
├── BudgetKiller.xcodeproj      # Open this in Xcode
├── BudgetKiller/               # App sources (synchronized root group)
│   ├── BudgetKillerApp.swift   # App entry, SwiftData container, schema
│   ├── ContentView.swift       # Tabs, onboarding gate, root navigation
│   ├── SetupView.swift         # Setup tab, analytics, onboarding carousel, About ABKI
│   ├── AppModels.swift         # UserProfileSettings, budgets, onboarding flags
│   ├── AssistantChatView.swift # AI Vault / assistant (large file)
│   ├── AdvancedBudgetTargetsSheet.swift  # Annual goal + category targets
│   ├── CategoryTrendAnalyticsSheet.swift
│   ├── LiquidGlassCard.swift
│   ├── Products.storekit       # Reference only at repo root in Xcode group
│   └── Assets.xcassets       # App icon, onboarding tips_* images
├── BudgetKillerTests/
├── BudgetKillerUITests/
├── scripts/                    # Maintainer git helpers (optional)
├── ci_scripts/                 # Xcode Cloud post-clone hook
├── docs/XCODE_SETUP.md         # Clone & open in Xcode from GitHub
├── README.md
└── COLLABORATOR_HANDOFF.md     # This file
```

---

## 3. How to build (local)

### Prerequisites

- macOS with **Xcode 16+** (iOS 17 SDK)
- Apple ID / team for **device** builds (Simulator does not require paid team)
- Git; if `/usr/bin/git` fails with an Xcode license error, use CLT git:

  ```bash
  export GIT=/Library/Developer/CommandLineTools/usr/bin/git
  ```

  Or accept the license once: `sudo xcodebuild -license accept`

### Open and run

1. Clone: `git clone https://github.com/msy79c97zp-cyber/ABKI.git && cd ABKI`
2. Open `BudgetKiller.xcodeproj`
3. Select scheme **BudgetKiller** → iPhone simulator (iOS 17+)
4. **Product → Run** (⌘R)

### Command-line build (CI-style)

```bash
cd /path/to/ABKI
xcodebuild -scheme BudgetKiller \
  -destination 'generic/platform=iOS Simulator' \
  build
```

Last verified successful on this machine: **Debug / iOS Simulator** (`BUILD SUCCEEDED`).

### Tests

```bash
xcodebuild -scheme BudgetKiller \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  test
```

Adjust simulator name to one installed on your Mac (`xcrun simctl list devices`).

---

## 4. SwiftData schema (do not break lightly)

Registered in `BudgetKillerApp.swift`:

- `RevenueStream`
- `ExpenseStream`
- `UserProfileSettings`
- `AIVaultRecord`

Notable `UserProfileSettings` fields added during recent work:

- `annualSavingsGoal` — yearly milestone; edited in **Budget Targets** sheet
- `monthEndReviewStatus` — gates month-end banner on Reserve analytics
- `hasCompletedOnboarding` — first-boot onboarding overlay

Default settings row is seeded on launch if missing.

---

## 5. Major features (current behavior)

### Onboarding

- Full-screen `OnboardingCarouselOverlay` on first boot (`ContentView` / `ContentRoot`)
- Six cards; Card 6 includes P&L legend and Secret Achievement copy (100% annual savings → rainbow slice Easter egg)
- Custom 5×5pt pagination dots; Tips reference from Setup reopens same carousel

### Setup tab

- **Secure analytics dashboard** — biometric gate, cash status modes (Current / Reserve / …), savings allocation %, expense breakdown
- **Advanced Savings** toggle opens `AdvancedBudgetTargetsSheet`
- **About ABKI** — manifesto, version/build from bundle, “Check for Updates” → `itms-apps://` (placeholder; replace with real App Store ID when known)

### Budget Targets sheet (`AdvancedBudgetTargetsSheet.swift`)

1. Glass intro card (copy describes yearly + monthly targets)
2. **Set Annual Savings Goal** row (same row geometry as income/expense targets; persists on focus loss / Done / dismiss)
3. Income and expense target matrices (traffic-light indicators in analytics)

### Annual savings / Reserve

- Savings slice **blue**; at **100%+ YTD vs `annualSavingsGoal`** on **Reserve** context, savings slice uses rainbow gradient (`usesPrismGradient`)
- Month-end review banner (when `monthEndReviewStatus == "visible"`, analytics unlocked, Reserve mode, goal &gt; 0)

---

## 6. Steps already completed (engineering history)

Recent `main` commits (newest first)—full log: `git log --oneline`

| Commit | Summary |
|--------|---------|
| `85d6619` | Annual savings: removed lock button; persist on dismiss |
| `0ae4e8a` | Annual savings row aligned with target geometry |
| `358360d` | Moved annual savings goal from dashboard → Budget Targets sheet |
| `a66c0b9` | About ABKI copy + subheadline fonts |
| `1f831f4` | About ABKI section + version + App Store button |
| `255670d` | Onboarding Card 6 caption (drop “interactive”) |
| `8bcd97a` | Custom onboarding pagination dots |
| … | Onboarding glass UI, carousel assets, `hasCompletedOnboarding`, etc. |

### Repository / tooling steps (Dec 2025)

1. Created GitHub repo **`msy79c97zp-cyber/ABKI`** (private)
2. Pushed full `main` history via **HTTPS** + **GitHub CLI** credential helper
3. Owner authenticated with `gh auth login` (device flow)
4. **`origin`** URL: `https://github.com/msy79c97zp-cyber/ABKI.git`  
   SSH push was failing until the deploy key is registered on GitHub; HTTPS + `gh` works today

---

## 7. Pending / known gaps

| Area | Status | Notes for collaborator |
|------|--------|----------------------|
| **App Store listing URL** | Placeholder | `SetupView` “Check for Updates” uses `itms-apps://://apple.com`; swap for real app ID URL before release |
| **StoreKit / tiers** | Preview + mocks | `Products.storekit` + simulated Silver purchase flow in Setup; wire real StoreKit 2 when preparing release |
| **Localizable.xcstrings** | Often dirty locally | Xcode may reorder keys; **avoid blind commits** unless strings were intentionally changed |
| **GitHub SSH git push** | Optional | Add `~/.ssh/id_ed25519.pub` to GitHub if you prefer SSH; run `gh auth setup-git` after Xcode license accepted |
| **Xcode license on build Mac** | Environment | Unaccepted license breaks default `/usr/bin/git` and `xcodebuild` on some machines |
| **CI** | Not configured | No GitHub Actions workflow yet; add `xcodebuild` job on `macos-14/15` runner when ready |
| **Category trend colors** | Optional parity | Mentioned in planning: align revenue colors in `CategoryTrendAnalyticsSheet` with Setup analytics |
| **Expense zero-balance legend** | Optional | Income legend has zero-target placeholders; expense side may need same parity |

---

## 8. Access and credentials needed

To work on this repo, the owner must grant:

1. **GitHub** — Collaborator access on [msy79c97zp-cyber/ABKI](https://github.com/msy79c97zp-cyber/ABKI) (read/write for code; admin for branch protection)
2. **Git auth** — One of:
   - `gh auth login` (recommended), then:
     ```bash
     git -c credential.helper='!gh auth git-credential' push
     ```
   - SSH key on GitHub account
   - HTTPS personal access token (classic: `repo` scope)
3. **Apple Developer** (only for device/TestFlight/App Store):
   - Team membership
   - Signing certificate + provisioning profile for `com.david.BudgetKiller`
   - Update **Signing & Capabilities** in Xcode if using a different team

No `.env` or API keys are required for core local ledger functionality (data stays on-device per product positioning).

---

## 9. Git workflow conventions (from team practice)

- **Do not commit** unless David explicitly approves (or your task explicitly includes “commit and push”)
- **Exclude** accidental `Localizable.xcstrings` churn unless localization was intentional
- **Do not** force-push `main` without owner approval
- Prefer focused commits with clear “why” messages; match existing style: short imperative subject lines

---

## 10. Suggested next tasks for a collaborator

1. **Smoke test** — Fresh Simulator: onboarding → Setup → unlock analytics → set annual goal in Budget Targets → verify Reserve chart / banner gating
2. **Add GitHub Actions** — `build` on pull requests using `xcodebuild` + Simulator destination
3. **App Store URL** — Replace update deep link when App Store Connect app exists
4. **Localization pass** — Stabilize `Localizable.xcstrings` vs hard-coded About/onboarding strings if going multilingual
5. **StoreKit** — Replace mock Silver tier handshake with production purchase flow when SKUs are final

---

## 11. Maintainer scripts

See `scripts/push-to-github-abki.sh` — optional helper to create repo (if missing) and push. Requires `gh` on PATH and `gh auth login`.

```bash
chmod +x scripts/push-to-github-abki.sh
./scripts/push-to-github-abki.sh
```

---

## 12. Contacts / handoff questions

Before changing persistence or bundle IDs, confirm with the repo owner:

- App Store Connect app record and team ID
- Final App Store URL for in-app “Check for Updates”
- Whether `ABKI` GitHub org/user naming is final (`msy79c97zp-cyber`)

---

*Last updated: December 2025 — reflects `main` through annual savings relocation, About ABKI, and GitHub publish to `msy79c97zp-cyber/ABKI`.*