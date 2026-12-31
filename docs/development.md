# Building Snipr

Use macOS 26 or later and Xcode with Swift 6.2 or later. Open `Package.swift` in Xcode or run the commands below at the repository root.

## Run locally

If you have no signing identity, run `scripts/create-dev-cert.sh` once. It creates a self-signed development identity in your login keychain. Reusing the same identity helps macOS remember screen recording permission across builds.

```sh
scripts/bundle.sh debug
```

This installs or replaces `/Applications/Snipr.app` and relaunches it. Omit `debug` for an optimized build. The script syncs the localization catalog. Review any changes to it before submitting a patch.

## Check your changes

```sh
swift build
swift test
swift format lint --strict -r Sources Tests
```

See the [architecture guide](architecture.md) for the capture flows. To change toolbar icons, edit `design/icons.html` and run `scripts/export-icons.sh` with Chrome installed.

## Build a ZIP

Use your own code signing identity. Find its 40-character fingerprint with `security find-identity -p codesigning`, then run the following command after replacing the placeholder.

```sh
SNIPR_RELEASE_IDENTITY='<fingerprint>' scripts/package.sh
```

For repeated builds, store the fingerprint with `git config --local snipr.signingIdentity '<fingerprint>'` and run `scripts/package.sh` directly. The environment variable takes precedence. Keep private keys out of the repository.

The script builds for Apple silicon (arm64), signs the app, and checks the extracted ZIP against the original bundle. It prints the SHA-256 digest of `dist/Snipr-<version>.zip`. It leaves the installed app and localization catalogs untouched and performs no upload.
