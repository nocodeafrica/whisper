# Public Mac release

Use an Apple silicon Mac with macOS 15 or later, Xcode, Python 3.9 or later and a Developer ID Application identity. The build runs `scripts/prepare-fluid.py` to fetch missing files and verify the pinned model, attribution and license. It verifies the files again in the disk image. The local installer in `scripts/package-app.sh` is for development. It does not produce the public disk image.

1. Confirm the version and build number match in the project, project.yml and local packaging script. Run the tests in [SETUP.md](../../SETUP.md).
2. Install the disk image tools in a separate environment. Use a Keychain identity and a [notarytool credential profile](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). Keep credentials outside the repository.

```sh
python3 -m venv .build/dmg-tools
.build/dmg-tools/bin/python -m pip install 'dmgbuild==1.6.7' 'ds-store==1.3.4' 'mac-alias==2.2.4'
export DMGBUILD="$PWD/.build/dmg-tools/bin/dmgbuild"
export SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export NOTARY_PROFILE="your-keychain-profile"
bash scripts/distribution/release.sh all
```

When using a temporary signing keychain, set `SIGN_KEYCHAIN` to its path. The script also supports an App Store Connect key through `NOTARY_KEY` (file path), `NOTARY_KEY_ID` and, for a team key, `NOTARY_ISSUER` in place of the profile.

The stages are `build`, `sign-app`, `image`, `sign-image` and `verify`. Run them individually to resume after a failed step. The script works under `.build/distribution`, without replacing a running copy. It checks both the app and the signed disk image, mounts the image read-only, compares the executable and writes a SHA-256 checksum. Only publish the final DMG and its matching checksum. Verify the public download with `bash scripts/distribution/release.sh verify /path/to/downloaded.dmg` while the staged app is present.

The release signs both the app and its disk image. Following [Apple’s packaging guidance](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution), only the outer disk image goes to the notary service. The release staples the ticket to the image and checks Gatekeeper for the mounted app as well as the image. If a signed image failed to upload, set `NOTARY_DIRECT_UPLOAD=1` and resume at `notarize-image` to use the direct S3 endpoint. Run `verify` before publishing.
