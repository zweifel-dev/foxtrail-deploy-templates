# Secret files for the Compose trial

Put two files here. Git ignores everything in this folder except this README.

| File | What it holds | Passed to Foxtrail as |
| --- | --- | --- |
| `github-app.pem` | Your GitHub App's private key, the whole `.pem` file you downloaded from the App's settings. | `FOXTRAIL_GITHUB_APP_PRIVATE_KEY_FILE` |
| `license.key` | Your Foxtrail license key. | `FOXTRAIL_LICENSE_KEY_FILE` |

Foxtrail runs as uid 1000 inside the container and must be able to read both files. On Linux, if your own uid is not 1000, make them readable with `chmod 644`; Docker Desktop on Windows and macOS needs nothing.

To try Foxtrail without a GitHub App, put the single word `not-configured` in `github-app.pem`. Code search then has nothing to index until you set up an App.
