# Sharing MD Preview

The app is **ad-hoc signed** (no Apple Developer certificate), so macOS
Gatekeeper will warn people who download it. Two ways to share:

## 1. Share the built app (non-technical recipients need one terminal command)

`build/package.sh` produces `build/MD Preview.zip` containing the app and
INSTALL.txt. Send that zip anywhere (email, Dropbox, AirDrop).

Recipients:

1. Unzip, drag **MD Preview.app** to `~/Applications`.
2. macOS will refuse to open it with a scary message ("cannot be opened" or
   "damaged") because it is unsigned and quarantined. One command removes the
   quarantine:

   ```bash
   xattr -dr com.apple.quarantine ~/Applications/MD\ Preview.app
   ```

3. Open it. First `.md` opens go through Finder → right-click → Open With →
   MD Preview (or `open -a 'MD Preview' file.md`).

macOS 15+ is stricter than older systems: for ad-hoc apps it usually offers
no "Open Anyway" button, so the `xattr` command is the reliable path.

## 2. Share the source (technical recipients, no Gatekeeper at all)

Invite them to the private repo (GitHub → Settings → Collaborators) or make
it public. They run:

```bash
git clone git@github.com:soobrosa/mdpreview.git
cd mdpreview && build/build.sh
open 'build/MD Preview Mac.app'
```

Requires Xcode Command Line Tools (`xcode-select --install`). Apps built
locally are not quarantined, so no warnings.

## 3. Proper signing (removes the warnings entirely)

Needs an **Apple Developer Program** membership ($99/year). Once you have it:

```bash
security create-keypair ...   # or create "Developer ID Application" cert at developer.apple.com
codesign --deep --force --options runtime --sign "Developer ID Application: <name> (TEAMID)" 'build/MD Preview Mac.app'
xcrun notarytool submit build/MD\ Preview.zip --keychain-profile <profile> --wait
xcrun stapler staple 'build/MD Preview Mac.app'
```

Then the zip opens on any Mac with at most a normal "downloaded from the
internet" dialog. `build/package.sh` will sign/notarize automatically when a
Developer ID identity is present.
