# Installing and publishing

All account settings are in one file, `Config/App.xcconfig`.

## On your own iPhone, free

1. In Xcode, open **Settings → Accounts** and add your Apple Account.
2. In `Config/App.xcconfig`, change `APP_BUNDLE_ID` to something of your own, such as `com.yourname.marginalia`.
3. Connect the iPhone, select it as the destination, then choose the **Marginalia** target, **Signing & Capabilities**, and your personal team.
4. Press Run. The first time, the phone asks you to turn on **Settings → Privacy & Security → Developer Mode**, and to trust yourself under **Settings → General → VPN & Device Management**.

With a free account the app stops opening after **seven days**. Press Run again to renew it; your library is kept. iCloud sync is not available to free accounts.

## With a paid developer account

Membership costs US$99 a year. The app then lasts a year on your devices, and you can use TestFlight, iCloud and the App Store.

### Turning on iCloud sync

1. In `Config/App.xcconfig`, uncomment the `CLOUD_CONTAINER` and `CODE_SIGN_ENTITLEMENTS` lines, and delete the empty `CLOUD_CONTAINER =` below them.
2. In **Signing & Capabilities**, check that the iCloud container is ticked. Add **Background Modes → Remote notifications** if you want changes to arrive while the app is closed.
3. Run the app and turn on sync in its Settings.
4. Before publishing, open the [CloudKit console](https://icloud.developer.apple.com) and deploy the schema to production. Without this step, sync works in development and fails in the App Store version.

## App Store

1. Rebuild the licences page from the exact packages in use:

   ```bash
   scripts/collect_licences.sh
   ```

2. Create the app in [App Store Connect](https://appstoreconnect.apple.com) with your bundle id. Check that the name is free: "Marginalia" may already be taken, in which case change `CFBundleDisplayName` in `Config/Info.plist`.
3. In Xcode, choose **Any iOS Device**, then **Product → Archive → Distribute App**. Raise `CURRENT_PROJECT_VERSION` for each upload.
4. Test through TestFlight first.
5. Fill in the listing:
   - **Privacy:** Data Not Collected
   - **Privacy policy:** a public address is required. A page saying that everything stays on the device is enough
   - **Encryption:** already answered in the app, which uses only standard HTTPS
   - **Age rating:** the collection includes serious literature with violence and mature themes, so answer accordingly
   - **Review notes:** say that books come from Project Gutenberg and Standard Ebooks, are in the US public domain, and are credited on each page. Reviewers often ask
6. **Choose countries with care.** Several books are still in copyright in countries that count from the author's death. The United States is the safe start. See [CATALOGUE.md](CATALOGUE.md).

"Project Gutenberg" is a registered trademark. Credit it as the source, as the app does, and do not suggest that it endorses the app.

## Automatic builds

`.github/workflows/ios.yml` builds the app on a Mac, runs every test and keeps screenshots of the main screens whenever code is pushed.
