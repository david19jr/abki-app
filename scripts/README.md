# Scripts

## `push-to-github-abki.sh`

Creates `ABKI` on GitHub under the authenticated `gh` user (if missing) and pushes `main`.

**Requires:** [GitHub CLI](https://cli.github.com/) (`brew install gh`) and `gh auth login`.

```bash
chmod +x scripts/push-to-github-abki.sh
./scripts/push-to-github-abki.sh
```

For day-to-day pushes after clone:

```bash
git push origin main
```

Use HTTPS credential helper if SSH is not configured:

```bash
git -c credential.helper='!gh auth git-credential' push origin main
```